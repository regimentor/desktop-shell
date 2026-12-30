package main

import (
	"bufio"
	"net"
	"strings"
	"testing"
	"time"
)

func TestIPC(t *testing.T) {
	h := newHub()
	h.publish(Snapshot{V: 1, Incus: true})
	for _, line := range []string{"", "invalid\n", "{\"v\":2,\"op\":\"status\"}\n", "{\"v\":1,\"op\":\"exec\"}\n", "{\"v\":1,\"op\":\"subscribe\"}\n"} {
		a, b := net.Pipe()
		defer b.Close()
		go h.serve(a, 50*time.Millisecond)
		b.SetDeadline(time.Now().Add(time.Second))
		if line != "" {
			b.Write([]byte(line))
		}
		reader := bufio.NewReader(b)
		reply, err := reader.ReadString('\n')
		if line == "" {
			if err == nil {
				t.Fatal("idle connection")
			}
			continue
		}
		if err != nil {
			t.Fatal(err)
		}
		if strings.Contains(line, "subscribe") {
			if !strings.Contains(reply, "\"incus\":true") {
				t.Fatal(reply)
			}
			h.publish(Snapshot{V: 1})
			next, err := reader.ReadString('\n')
			if err != nil || !strings.Contains(next, "\"incus\":false") {
				t.Fatal(next, err)
			}
		} else if !strings.Contains(reply, "\"error\":\"") || strings.Contains(reply, "\"error\":\"\"") {
			t.Fatal(reply)
		}
	}
}
