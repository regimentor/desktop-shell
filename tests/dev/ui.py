"""Isolated launcher and a disposable v1 server, with a forced reconnect."""
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import tempfile
import time

root = Path(__file__).resolve().parents[2]
state = dict(v=1, incus=True, error='', containers=[dict(
    project='default', name='dev', os='Arch', ip=[], status='Running', error='', auto=True,
    ports=[dict(source=p, host=p, status=s, reason='', address='127.0.0.1', excluded=False)
           for p, s in [(3000, 'forwarded'), (4000, 'conflict')]])])


def request(conn):
    return json.loads(conn.makefile('rb').readline())


with tempfile.TemporaryDirectory() as temp, socket.socket(socket.AF_UNIX) as server:
    work = Path(temp)
    for module in ('launcher', 'shared', 'notifications'):
        shutil.copytree(root/module, work/module, symlinks=True)
    (work/'shell.qml').write_text((root/'tests/dev/ui.qml').read_text().replace('../../launcher', 'launcher'))
    server.bind(str(work/'daevox-dev.sock'))
    server.listen()
    server.settimeout(7)
    display = Path(os.environ['XDG_RUNTIME_DIR']) / os.environ['WAYLAND_DISPLAY']
    env = dict(os.environ, XDG_RUNTIME_DIR=temp, WAYLAND_DISPLAY=str(display))
    proc = subprocess.Popen(['qs', '--no-color', '--path', str(work/'shell.qml')], env=env,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    try:
        for index in range(2):
            with server.accept()[0] as stream:
                stream.settimeout(4)
                assert request(stream) == dict(v=1, op='subscribe')
                stream.sendall(json.dumps(state).encode()+b'\n')
                if index == 0:
                    with server.accept()[0] as action:
                        action.settimeout(4)
                        q = request(action)
                        assert q['op'] == 'exclude' and q['port'] == 4000
                        action.sendall(b'{"v":1,"error":"denied"}\n')
                    time.sleep(.5)
                else:
                    proc.wait(timeout=5)
    finally:
        if proc.poll() is None:
            proc.terminate()
        output = proc.communicate(timeout=3)[0]
        print(output)
    assert 'DEV_PASS' in output and not any(w in output for w in
        ('DEV_FAIL', 'TypeError', 'ReferenceError', 'Binding loop', 'Unable to assign'))
