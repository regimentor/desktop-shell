package main

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"maps"
	"net"
	"slices"
	"strconv"
	"strings"
	"time"
)

type Device map[string]string
type Devices map[string]Device
type Port struct {
	Source   int    `json:"source"`
	Host     int    `json:"host"`
	Address  string `json:"address"`
	Status   string `json:"status"`
	Reason   string `json:"reason"`
	Excluded bool   `json:"excluded"`
}
type Planner struct {
	Key       []byte
	Available func(int) bool
	Delay     time.Duration
	missing   map[string]time.Time
	inherited Devices
}

func (r *Planner) name(x Container, uuid string, d Device) string {
	mac := hmac.New(sha256.New, r.Key)
	json.NewEncoder(mac).Encode([]any{x.id(), uuid, d})
	return fmt.Sprintf("daevox-%x", mac.Sum(nil)[:16])
}
func available(p int) bool {
	l, e := net.Listen("tcp4", "127.0.0.1:"+strconv.Itoa(p))
	if e != nil {
		return false
	}
	l.Close()
	return true
}
func (f Policy) reason(p int) string {
	switch {
	case slices.Contains(f.Exclude, p):
		return "exclude_ports"
	case p < f.Min || p > f.Max:
		return "outside range"
	case len(f.Include) > 0 && !slices.Contains(f.Include, p):
		return "outside include_ports"
	}
	return ""
}

// Plan only runs after a complete scan or explicit cleanup. The caller
// commits the entire diff conditionally against the observed Incus ETag.
func (r *Planner) Plan(x Container, uuid string, devices Devices, listeners map[int]string, cleanup bool) ([]Port, Devices) {
	if r.missing == nil {
		r.missing = map[string]time.Time{}
	}
	next := maps.Clone(devices)
	if next == nil {
		next = Devices{}
	}
	ports := []Port{}

	for name, d := range devices {
		if d["type"] != "proxy" || !strings.HasPrefix(name, "daevox-") || name != r.name(x, uuid, d) {
			continue
		}
		_, src, _ := net.SplitHostPort(strings.TrimPrefix(d["connect"], "tcp:"))
		p, _ := strconv.Atoi(src)
		_, dst, _ := net.SplitHostPort(strings.TrimPrefix(d["listen"], "tcp:"))
		h, _ := strconv.Atoi(dst)
		delete(next, name)
		if d["bind"] == "container" {
			continue
		}
		if !cleanup && x.Auto && x.Forward.reason(p) == "" {
			if _, ok := listeners[p]; !ok {
				if _, ok := r.missing[name]; !ok {
					r.missing[name] = time.Now()
				}
				if time.Since(r.missing[name]) < r.Delay {
					next[name] = d
					ports = append(ports, Port{Source: p, Host: h, Status: "pending", Reason: "cleanup delay"})
					continue
				}
			}
		}
		delete(r.missing, name)
	}
	used := map[int]bool{}
	for _, p := range slices.Sorted(maps.Keys(listeners)) {
		addr := listeners[p]
		key := strconv.Itoa(p)
		h := x.Forward.Map[key]
		if h == 0 {
			h = p
		}
		d := Device{"type": "proxy", "listen": "tcp:127.0.0.1:" + strconv.Itoa(h), "connect": "tcp:" + net.JoinHostPort(addr, key)}
		name := r.name(x, uuid, d)
		row := Port{Source: p, Host: h, Address: addr, Status: "detected", Reason: x.Forward.reason(p), Excluded: slices.Contains(x.Forward.Exclude, p)}
		switch {
		case row.Reason != "":
			row.Status = "excluded"
		case cleanup || !x.Auto:
			row.Reason = "auto off"
		case maps.Equal(devices[name], d):
			row.Status = "forwarded"
			next[name] = d
			used[h] = true
		case devices[name] != nil || r.inherited[name] != nil:
			row.Status = "conflict"
			row.Reason = "device name already in use"
		case used[h] || !r.Available(h):
			row.Status = "conflict"
			row.Reason = "127.0.0.1 unavailable"
		default:
			next[name] = d
			row.Status = "pending"
			used[h] = true
		}
		ports = append(ports, row)
	}
	slices.SortFunc(ports, func(a, b Port) int { return a.Source - b.Source })
	return ports, next
}
