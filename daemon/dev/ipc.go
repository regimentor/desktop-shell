package main

import (
	"bufio"
	"bytes"
	"encoding/json"
	"io"
	"net"
	"reflect"
	"slices"
	"sync"
	"time"
)

type job struct {
	q      Command
	result chan Snapshot
	until  time.Time
}
type hub struct {
	mu      sync.Mutex
	latest  Snapshot
	changed chan struct{}
	jobs    chan job
}

func newHub() *hub { return &hub{changed: make(chan struct{}), jobs: make(chan job, 16)} }
func (h *hub) publish(s Snapshot) {
	h.mu.Lock()
	defer h.mu.Unlock()
	if reflect.DeepEqual(h.latest, s) {
		return
	}
	h.latest = s
	close(h.changed)
	h.changed = make(chan struct{})
}
func (h *hub) current() (Snapshot, chan struct{}) {
	h.mu.Lock()
	defer h.mu.Unlock()
	return h.latest, h.changed
}
func (h *hub) run(e *Engine) {
	h.publish(e.Refresh(Command{}))
	for {
		timer := time.NewTimer(e.Interval)
		select {
		case <-timer.C:
			h.publish(e.Refresh(Command{}))
		case j := <-h.jobs:
			timer.Stop()
			if time.Now().After(j.until) {
				continue
			}
			before, _ := h.current()
			if j.q.Op == "start" || j.q.Op == "stop" || j.q.Op == "restart" {
				transition := before
				transition.Containers = slices.Clone(before.Containers)
				for i, v := range transition.Containers {
					if v.Project == j.q.Project && v.Name == j.q.Name {
						transition.Containers[i].Status = "Stopping"
						if j.q.Op == "start" {
							transition.Containers[i].Status = "Starting"
						}
					}
				}
				h.publish(transition)
			}
			if err := e.Action(j.q); err != nil {
				h.publish(before)
				j.result <- Snapshot{V: 1, Error: err.Error()}
				continue
			}
			s := e.Refresh(j.q)
			if !j.q.Dry {
				h.publish(s)
			}
			j.result <- s
		}
	}
}
func (h *hub) serve(conn net.Conn, timeout time.Duration) {
	defer conn.Close()
	conn.SetReadDeadline(time.Now().Add(timeout))
	line, err := bufio.NewReaderSize(conn, 4096).ReadSlice('\n')
	if err != nil {
		return
	}
	send := func(s Snapshot) error {
		conn.SetWriteDeadline(time.Now().Add(timeout))
		return json.NewEncoder(conn).Encode(s)
	}
	fail := func(message string) { send(Snapshot{V: 1, Error: message}) }
	var q Command
	dec := json.NewDecoder(bytes.NewReader(line))
	dec.DisallowUnknownFields()
	if dec.Decode(&q) != nil || dec.Decode(new(any)) != io.EOF || q.V != 1 || q.Dry && q.Op != "scan" && q.Op != "cleanup" {
		fail("invalid v1 request")
		return
	}
	switch q.Op {
	case "subscribe", "status", "containers", "ports":
		conn.SetReadDeadline(time.Time{})
		done := make(chan struct{})
		if q.Op == "subscribe" {
			go func() { conn.Read(make([]byte, 1)); close(done) }()
		}
		for {
			s, changed := h.current()
			if s.V == 1 {
				if send(s) != nil || q.Op != "subscribe" {
					return
				}
			}
			select {
			case <-done:
				return
			case <-changed:
			case <-time.After(10 * time.Second):
				if s.V == 0 {
					fail("initial scan timeout")
					return
				}
			}
		}
	case "scan", "cleanup", "auto", "map", "exclude", "restore", "start", "stop", "restart":
		j := job{q, make(chan Snapshot, 1), time.Now().Add(25 * time.Second)}
		select {
		case h.jobs <- j:
		default:
			fail("busy")
			return
		}
		select {
		case s := <-j.result:
			send(s)
		case <-time.After(time.Until(j.until)):
			fail("operation timeout")
		}
	default:
		fail("unknown command")
	}
}
