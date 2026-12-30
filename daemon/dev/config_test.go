package main

import (
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
)

func fixture(t *testing.T) string {
	path := filepath.Join(t.TempDir(), "config.toml")
	if err := os.WriteFile(path, []byte(strings.ReplaceAll(example, "@USER@", "tester")), 0600); err != nil {
		t.Fatal(err)
	}
	return path
}
func TestSettings(t *testing.T) {
	path := fixture(t)
	s := &Settings{Path: path}
	if _, e := s.Load(); e != nil {
		t.Fatal(e)
	}
	var wg sync.WaitGroup
	for p := 3000; p < 3010; p++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			if e := s.Edit(Command{Op: "map", Project: "default", Name: "dev", Port: p, Host: p + 100}); e != nil {
				t.Error(e)
			}
		}()
	}
	wg.Wait()
	c, e := s.Load()
	if e != nil || len(c.Containers[0].Forward.Map) != 10 {
		t.Fatal(c, e)
	}
	for _, bad := range []string{"listen_address = '0.0.0.0'", "unknown = true", "min_port = 0"} {
		os.WriteFile(path, []byte("[[containers]]\nname='dev'\nproject='default'\nuser='tester'\n[containers.forward]\n"+bad), 0600)
		if _, e = s.Load(); e == nil {
			t.Fatal(bad)
		}
	}
}
func TestRejectIncompleteFile(t *testing.T) {
	path := fixture(t)
	b, _ := os.ReadFile(path)
	for _, bad := range []string{"", strings.Replace(string(b), "127.0.0.1", "0.0.0.0", 1), strings.Replace(string(b), "min_port = 1024", "min_port = 0", 1), string(b) + "bad = 12\n"} {
		if e := os.WriteFile(path, []byte(bad), 0600); e != nil {
			t.Fatal(e)
		}
		if _, e := (&Settings{Path: path}).Load(); e == nil {
			t.Fatal("incomplete file accepted")
		}
	}
}
