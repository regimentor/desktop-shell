package main

import (
	"bufio"
	"context"
	"crypto/rand"
	"io"
	"net/http"
	"os"
	"os/exec"
	"strconv"
	"testing"
	"time"
)

func TestLiveIncus(t *testing.T) {
	name := os.Getenv("DAEVOX_TEST_CONTAINER")
	if name == "" {
		t.Skip("opt-in live test")
	}
	s := Settings{Path: fixture(t)}
	c, _ := s.Load()
	x := c.Containers[0]
	x.Name = name
	if e := c.validate(); e != nil || !identifier.MatchString(name) {
		t.Fatal("bad name")
	}
	a := localIncus()
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	d, e := a.Get(ctx, x)
	if e != nil {
		t.Fatal(e)
	}
	cmd := exec.CommandContext(ctx, "incus", "exec", "--force-local", "-T", name, "--", "timeout", "35", "python3", "-u", "-c", `import http.server
class Handler(http.server.BaseHTTPRequestHandler):
 def do_GET(self):
  self.send_response(200)
  self.end_headers()
  self.wfile.write(b'daevox-test')
s=http.server.HTTPServer(('127.0.0.1',0),Handler)
print(s.server_port)
s.handle_request()`)
	pipe, _ := cmd.StdoutPipe()
	if e = cmd.Start(); e != nil {
		t.Fatal(e)
	}
	defer func() { cancel(); cmd.Wait() }()
	line := bufio.NewScanner(pipe)
	if !line.Scan() {
		t.Fatal("no loopback server")
	}
	p, _ := strconv.Atoi(line.Text())
	x.Forward.Include = []int{p}
	r := Planner{Key: make([]byte, 32), Available: available}
	rand.Read(r.Key)
	l, e := a.Scan(ctx, x)
	if e != nil || l[p] != "127.0.0.1" {
		t.Fatal(l, e)
	}
	_, next := r.Plan(x, d.Config["volatile.uuid"], d.Devices, l, false)
	if len(next) != len(d.Devices)+1 {
		t.Fatal("port unavailable")
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 15*time.Second)
		defer stop()
		current, e := a.Get(cleanup, x)
		if e != nil {
			t.Fatal(e)
		}
		_, clean := r.Plan(x, current.Config["volatile.uuid"], current.Devices, nil, true)
		if len(clean) != len(current.Devices) {
			if e = a.Update(cleanup, x, current, clean); e != nil {
				t.Fatal(e)
			}
		}
		current, e = a.Get(cleanup, x)
		if e != nil || len(current.Devices) != len(d.Devices) {
			t.Fatal("check cleanup", e, current.Devices)
		}
	}()
	if e = a.Update(ctx, x, d, next); e != nil {
		t.Fatal(e)
	}
	client := http.Client{Timeout: 4 * time.Second}
	res, e := client.Get("http://127.0.0.1:" + line.Text())
	if e != nil {
		t.Fatal(e)
	}
	defer res.Body.Close()
	b, _ := io.ReadAll(res.Body)
	if string(b) != "daevox-test" {
		t.Fatal(string(b))
	}
	t.Log("loopback HTTP", p)
}
