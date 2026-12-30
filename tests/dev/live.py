"""Opt-in. Run against an existing unprivileged container with Python and ss."""
import argparse
import getpass
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time
import urllib.request

root = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser()
parser.add_argument('container')
args = parser.parse_args()
server = """
import http.server, socket, threading, time
class Handler(http.server.BaseHTTPRequestHandler):
 def do_GET(self):
  self.send_response(200)
  self.end_headers()
  self.wfile.write(b'daevox-loopback')
class IPv6(http.server.HTTPServer):
 address_family = socket.AF_INET6
servers = [cls((addr,0),Handler) for cls,addr in [(http.server.HTTPServer,'127.0.0.1'),(IPv6,'::1')]]
for s in servers:
 threading.Thread(target=s.serve_forever, daemon=True).start()
print(*(s.server_port for s in servers),flush=True)
input()
"""
with tempfile.TemporaryDirectory(prefix='daevox-live-') as directory:
    work = Path(directory)
    binary = work/'daevox-dev'
    env = dict(os.environ, XDG_RUNTIME_DIR=directory, XDG_STATE_HOME=directory, XDG_CONFIG_HOME=directory)
    source = root/'daemon/dev'
    subprocess.run(['go', 'build', '-o', binary, '.'], cwd=source, check=True)
    config = source/'config.toml'
    (work/'daevox-dev-config').mkdir()
    env['XDG_CONFIG_HOME'] = str(work/'daevox-dev-config')
    env['XDG_STATE_HOME'] = str(work/'state')
    settings = Path(env['XDG_CONFIG_HOME'])/'daevox-dev/config.toml'
    settings.parent.mkdir()
    guest = subprocess.Popen(['incus','exec','--force-local','-T',args.container,'--','timeout','60',
                              'python3','-u','-c',server],stdin=subprocess.PIPE,stdout=subprocess.PIPE,text=True)
    daemon = None

    def cli(*words):
        return json.loads(subprocess.check_output([binary,*words,'--json'],env=env,timeout=30))

    def wait_for(predicate):
        until = time.monotonic()+15
        while time.monotonic()<until:
            if daemon.poll() is not None:
                raise RuntimeError('daemon exited')
            if (work/'daevox-dev.sock').exists():
                try:
                    snapshot = cli('status')
                    if predicate(snapshot['containers'][0]['ports'] or []):
                        return
                except subprocess.CalledProcessError:
                    pass
            time.sleep(.15)
        raise AssertionError('timeout')

    try:
        ports = list(map(int,guest.stdout.readline().split()))
        assert len(set(ports))==2
        settings.write_text(config.read_text().replace('@USER@',getpass.getuser())
            .replace('name = "dev"', 'name = '+json.dumps(args.container))
            .replace('include_ports = []', 'include_ports = '+json.dumps(ports))
            .replace('"2s"', '"500ms"').replace('"5s"', '"2s"'))
        cli('config','validate')
        for attempt in range(2):
            daemon = subprocess.Popen([binary,'serve'],env=env)
            wait_for(lambda rows: sorted(p['source'] for p in rows if p['status']=='forwarded')==sorted(ports))
            assert (work/'daevox-dev.sock').stat().st_mode & 0o777 == 0o600
            assert len(cli('cleanup','--dry-run')['containers'][0]['ports'])==2
            if not attempt:
                daemon.terminate()
                daemon.wait(timeout=5)
            for port in ports:
                with urllib.request.urlopen(f'http://127.0.0.1:{port}',timeout=3) as response:
                    assert response.read()==b'daevox-loopback'
        guest.communicate('\n', timeout=5)
        wait_for(lambda rows: any(p['status']=='pending' for p in rows))
        wait_for(lambda rows: not any(p['source'] in ports for p in rows))
        print('LIVE PASS',ports,'IPv4 and IPv6, daemon restart, grace, cleanup')
    finally:
        if guest.poll() is None:
            guest.communicate('\n',timeout=5)
        if daemon is not None:
            if daemon.poll() is not None:
                daemon = subprocess.Popen([binary,'serve'],env=env)
                time.sleep(1)
            try:
                cli('cleanup')
            finally:
                daemon.terminate()
                daemon.wait(timeout=5)
