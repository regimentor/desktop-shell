package main

import (
	"crypto/rand"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"time"
)

const version = "1.0.0"

func stateDir() (string, error) {
	base := os.Getenv("XDG_STATE_HOME")
	if base == "" {
		home, e := os.UserHomeDir()
		if e != nil {
			return "", e
		}
		base = filepath.Join(home, ".local/state")
	}
	if !filepath.IsAbs(base) {
		return "", errors.New("absolute XDG_STATE_HOME required")
	}
	return filepath.Join(base, "daevox-dev"), nil
}
func stateKey(dir string) ([]byte, error) {
	if e := os.MkdirAll(dir, 0700); e != nil {
		return nil, e
	}
	path := filepath.Join(dir, "owner.key")
	b, e := os.ReadFile(path)
	if os.IsNotExist(e) {
		b = make([]byte, 32)
		if _, e = rand.Read(b); e != nil {
			return nil, e
		}
		f, e := os.OpenFile(path, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0600)
		if e != nil {
			return nil, e
		}
		_, e = f.Write(b)
		if err := f.Close(); e == nil {
			e = err
		}
		return b, e
	}
	if e != nil {
		return nil, e
	}
	if len(b) != 32 {
		return nil, errors.New("invalid ownership key")
	}
	return b, nil
}
func daemon(path string, s *Settings) error {
	c, e := s.Load()
	if e != nil {
		return e
	}
	var level slog.Level
	level.UnmarshalText([]byte(c.General.Level))
	slog.SetDefault(slog.New(slog.NewJSONHandler(os.Stderr, &slog.HandlerOptions{Level: level})))
	lock, e := os.OpenFile(path+".lock", os.O_CREATE|os.O_RDWR, 0600)
	if e != nil {
		return e
	}
	defer lock.Close()
	if e = syscall.Flock(int(lock.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); e != nil {
		return e
	}
	dir, e := stateDir()
	if e != nil {
		return e
	}
	key, e := stateKey(dir)
	if e != nil {
		return e
	}
	if f, err := os.Lstat(path); err == nil && f.Mode()&os.ModeSocket != 0 {
		if e = os.Remove(path); e != nil {
			return e
		}
	}
	l, e := net.Listen("unix", path)
	if e != nil {
		return e
	}
	defer l.Close()
	if e = os.Chmod(path, 0600); e != nil {
		return e
	}
	h := newHub()
	go h.run(&Engine{Registry: filepath.Join(dir, "managed.json"), API: localIncus(), Settings: s, Interval: 2 * time.Second, Planner: Planner{Key: key, Available: available}})
	slog.Info("ready", "socket", path)
	slots := make(chan struct{}, 64)
	for {
		conn, e := l.Accept()
		if e != nil {
			return e
		}
		select {
		case slots <- struct{}{}:
			go func() { defer func() { <-slots }(); h.serve(conn, 5*time.Second) }()
		default:
			conn.Close()
		}
	}
}
func run(args []string) error {
	asJSON := slices.Contains(args, "--json")
	dry := slices.Contains(args, "--dry-run")
	args = slices.DeleteFunc(args, func(a string) bool { return a == "--dry-run" || a == "--json" })
	op := strings.Join(args, " ")
	if dry && op != "scan" && op != "cleanup" {
		return errors.New("dry-run applies to scan and cleanup")
	}
	if op == "version" {
		if asJSON {
			return json.NewEncoder(os.Stdout).Encode(map[string]any{"version": version, "v": 1})
		}
		fmt.Println(version)
		return nil
	}
	config, e := os.UserConfigDir()
	if e != nil {
		return e
	}
	s := &Settings{Path: filepath.Join(config, "daevox-dev/config.toml")}
	if op == "config validate" {
		if _, e = s.Load(); e != nil {
			return e
		}
		if asJSON {
			fmt.Println(`{"valid":true}`)
		} else {
			fmt.Println("OK", s.Path)
		}
		return nil
	}
	dir := os.Getenv("XDG_RUNTIME_DIR")
	if !filepath.IsAbs(dir) {
		return errors.New("XDG_RUNTIME_DIR required")
	}
	path := filepath.Join(dir, "daevox-dev.sock")
	if op == "serve" {
		return daemon(path, s)
	}
	if !slices.Contains([]string{"status", "containers", "ports", "scan", "cleanup"}, op) {
		return errors.New("usage: daevox-dev status|containers|ports|scan|cleanup|config validate|version [--json] [--dry-run]")
	}
	conn, e := net.DialTimeout("unix", path, 2*time.Second)
	if e != nil {
		return e
	}
	defer conn.Close()
	conn.SetDeadline(time.Now().Add(28 * time.Second))
	if e = json.NewEncoder(conn).Encode(Command{V: 1, Op: op, Dry: dry}); e != nil {
		return e
	}
	var snap Snapshot
	if e = json.NewDecoder(conn).Decode(&snap); e != nil {
		return e
	}
	if snap.V != 1 {
		return errors.New("protocol mismatch")
	}
	if asJSON {
		if e = json.NewEncoder(os.Stdout).Encode(snap); e != nil {
			return e
		}
	}
	if snap.Error != "" {
		return errors.New(snap.Error)
	}
	if !asJSON && op == "status" {
		fmt.Println("Incus:", snap.Incus)
	}
	var failed bool
	for _, x := range snap.Containers {
		failed = failed || x.Error != ""
		if asJSON {
			continue
		}
		id := x.Project + "/" + x.Name
		if op != "ports" || x.Error != "" {
			fmt.Println(id, x.Status, x.OS, x.IP, "auto", x.Auto, x.Error)
		}
		if op != "containers" {
			for _, p := range x.Reverse {
				fmt.Printf("%s tcp host %s:%d -> guest 127.0.0.1:%d %s\n", id, p.Address, p.Host, p.Source, p.Status)
			}
			for _, p := range x.Ports {
				fmt.Printf("%s tcp %s:%d -> 127.0.0.1:%d %s %s\n", id, p.Address, p.Source, p.Host, p.Status, p.Reason)
			}
		}
	}
	if failed && (op == "scan" || op == "cleanup") {
		return errors.New("one or more containers failed")
	}
	return nil
}
func main() {
	syscall.Umask(0077)
	if e := run(os.Args[1:]); e != nil {
		slog.Error("daevox-dev", "error", e)
		os.Exit(1)
	}
}
