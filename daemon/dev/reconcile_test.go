package main

import (
	"testing"
	"time"
)

func TestListeners(t *testing.T) {
	l, e := Listeners("LISTEN 0 128 [::]:3000 [::]:*\nLISTEN 0 1 127.0.0.1:3000 0.0.0.0:*\nLISTEN 0 5 *:4000 *:*\nLISTEN 0 1 [::1]:5000 [::]:*\nLISTEN 0 1 0.0.0.0:6000 *:*")
	if e != nil || len(l) != 4 || l[3000] != "127.0.0.1" || l[4000] != "::1" || l[5000] != "::1" || l[6000] != "127.0.0.1" {
		t.Fatal(l, e)
	}
	if _, e = Listeners("broken"); e == nil {
		t.Fatal("malformed scan accepted")
	}
}
func TestReconcile(t *testing.T) {
	s := Settings{Path: fixture(t)}
	c, _ := s.Load()
	x := c.Containers[0]
	x.Forward.Include = []int{3000, 4000, 5355}
	x.Forward.Map = map[string]int{"3000": 8000}
	manual := Device{"type": "proxy", "listen": "tcp:127.0.0.1:4000", "connect": "tcp:127.0.0.1:4000"}
	devices := Devices{"daevox-fake": manual}
	r := Planner{Key: []byte("test"), Available: func(p int) bool { return p != 4000 }}
	ports, next := r.Plan(x, "uuid", devices, map[int]string{3000: "::1", 4000: "127.0.0.1", 5000: "::1", 5355: "::1"}, false)
	if len(next) != 2 || ports[0].Host != 8000 || ports[1].Status != "conflict" || ports[2].Status != "excluded" || ports[3].Status != "excluded" {
		t.Fatal(ports, next)
	}
	r = Planner{Key: r.Key, Available: func(int) bool { return false }}
	ports, again := r.Plan(x, "uuid", next, map[int]string{3000: "::1"}, false)
	if len(again) != 2 || ports[0].Status != "forwarded" {
		t.Fatal(ports, again)
	}
	_, clean := r.Plan(x, "uuid", again, nil, true)
	if len(clean) != 1 || clean["daevox-fake"]["type"] != "proxy" {
		t.Fatal(clean)
	}
	for k, d := range again {
		if k != "daevox-fake" {
			d["nat"] = "false"
		}
	}
	_, clean = r.Plan(x, "uuid", again, nil, true)
	if len(clean) != 2 {
		t.Fatal("modified proxy removed")
	}
}
func TestManualReplacementAndGrace(t *testing.T) {
	s := Settings{Path: fixture(t)}
	c, _ := s.Load()
	x := c.Containers[0]
	r := Planner{Key: []byte("key"), Delay: time.Hour, Available: func(int) bool { return true }}
	live := map[int]string{3000: "127.0.0.1"}
	_, devices := r.Plan(x, "uuid", nil, live, false)
	ports, kept := r.Plan(x, "uuid", devices, nil, false)
	if len(kept) != 1 || ports[0].Status != "pending" {
		t.Fatal(ports, kept)
	}
	for name, d := range devices {
		d["listen"] = "tcp:127.0.0.1:2222"
		_, next := r.Plan(x, "uuid", devices, live, false)
		if next[name]["listen"] != d["listen"] {
			t.Fatal("overwrote edited device")
		}
	}
}
