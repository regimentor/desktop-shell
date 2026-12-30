package main

import (
	"bytes"
	_ "embed"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"sync"
	"time"

	"github.com/pelletier/go-toml/v2"
)

//go:embed config.toml
var example string

type Command struct {
	V       int    `json:"v"`
	Op      string `json:"op"`
	Project string `json:"project,omitempty"`
	Name    string `json:"name,omitempty"`
	Port    int    `json:"port,omitempty"`
	Host    int    `json:"host,omitempty"`
	Enabled bool   `json:"enabled,omitempty"`
	Dry     bool   `json:"dry,omitempty"`
}
type Config struct {
	General struct {
		Scan    string `toml:"scan_interval"`
		Delay   string `toml:"cleanup_delay"`
		Timeout string `toml:"operation_timeout"`
		Level   string `toml:"log_level"`
	} `toml:"general"`
	Containers []Container `toml:"containers"`
}
type Container struct {
	Name          string `toml:"name"`
	Project       string `toml:"project"`
	User          string `toml:"user"`
	Enabled       bool   `toml:"enabled"`
	Auto          bool   `toml:"auto_forward"`
	Reverse       bool   `toml:"reverse_forward"`
	DockerNetwork string `toml:"docker_network"`
	Forward       Policy `toml:"forward"`
}
type Policy struct {
	Address  string         `toml:"listen_address"`
	Min      int            `toml:"min_port"`
	Max      int            `toml:"max_port"`
	Include  []int          `toml:"include_ports"`
	Exclude  []int          `toml:"exclude_ports"`
	Conflict string         `toml:"conflict_policy"`
	Map      map[string]int `toml:"port_map"`
}

func (c Container) id() string        { return c.Project + "/" + c.Name }
func duration(s string) time.Duration { d, _ := time.ParseDuration(s); return d }

var identifier = regexp.MustCompile("^[a-zA-Z_][a-zA-Z0-9_-]{0,62}$")

func valid(p int) bool { return p > 0 && p <= 65535 }
func (c Config) validate() error {
	if c.Containers == nil {
		return errors.New("missing containers list")
	}
	g := c.General
	for _, v := range []string{g.Scan, g.Delay, g.Timeout} {
		d, e := time.ParseDuration(v)
		if e != nil || d < 0 || d > 24*time.Hour {
			return fmt.Errorf("invalid duration %q", v)
		}
	}
	if duration(g.Scan) < 200*time.Millisecond || duration(g.Timeout) < time.Second || duration(g.Timeout) > time.Minute || !slices.Contains([]string{"info", "debug", "warn", "error"}, g.Level) {
		return errors.New("invalid general settings")
	}
	seen := map[string]bool{}
	for _, x := range c.Containers {
		if !identifier.MatchString(x.Name) || !identifier.MatchString(x.Project) || !identifier.MatchString(x.User) || x.User == "root" || seen[x.id()] {
			return fmt.Errorf("invalid or duplicate container %s or user", x.id())
		}
		seen[x.id()] = true
		f := x.Forward
		if f.Address != "127.0.0.1" || f.Conflict != "skip" || !valid(f.Min) || !valid(f.Max) || f.Min > f.Max {
			return fmt.Errorf("invalid forward policy for %s", x.id())
		}
		for _, ports := range [][]int{f.Include, f.Exclude} {
			for _, p := range ports {
				if !valid(p) {
					return fmt.Errorf("invalid port %d", p)
				}
			}
		}
		for k, v := range f.Map {
			p, e := strconv.Atoi(k)
			if e != nil || strconv.Itoa(p) != k || !valid(p) || !valid(v) {
				return fmt.Errorf("invalid mapping %s", k)
			}
		}
	}
	return nil
}

type Settings struct {
	Path string
	mu   sync.Mutex
}

func (s *Settings) Load() (Config, error) {
	var c Config
	c.General.Scan = "2s"
	c.General.Delay = "5s"
	c.General.Timeout = "10s"
	c.General.Level = "info"
	b, e := os.ReadFile(s.Path)
	if e != nil {
		return c, e
	}
	if e = toml.NewDecoder(bytes.NewReader(b)).DisallowUnknownFields().Decode(&c); e != nil {
		return c, e
	}
	return c, c.validate()
}
func (s *Settings) Edit(q Command) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	c, e := s.Load()
	if e != nil {
		return e
	}
	for i := range c.Containers {
		x := &c.Containers[i]
		if x.Name != q.Name || x.Project != q.Project || !x.Enabled {
			continue
		}
		f := &x.Forward
		if q.Op != "auto" && !valid(q.Port) {
			return errors.New("invalid port")
		}
		switch q.Op {
		case "auto":
			x.Auto = q.Enabled
		case "map":
			if f.Map == nil {
				f.Map = map[string]int{}
			}
			key := strconv.Itoa(q.Port)
			if q.Host == q.Port {
				delete(f.Map, key)
			} else {
				f.Map[key] = q.Host
			}
		case "exclude":
			if !slices.Contains(f.Exclude, q.Port) {
				f.Exclude = append(f.Exclude, q.Port)
			}
		case "restore":
			f.Exclude = slices.DeleteFunc(f.Exclude, func(p int) bool { return p == q.Port })
		default:
			return errors.New("unknown setting")
		}
		if e = c.validate(); e != nil {
			return e
		}
		b, e := toml.Marshal(c)
		if e != nil {
			return e
		}
		return writeAtomic(s.Path, b)
	}
	return errors.New("container not enabled")
}
func writeAtomic(path string, b []byte) error {
	tmp, e := os.CreateTemp(filepath.Dir(path), ".config-*")
	if e != nil {
		return e
	}
	defer os.Remove(tmp.Name())
	_, e = tmp.Write(b)
	if e == nil {
		e = tmp.Sync()
	}
	if err := tmp.Close(); e == nil {
		e = err
	}
	if e != nil {
		return e
	}
	return os.Rename(tmp.Name(), path)
}
