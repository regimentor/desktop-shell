package main

import (
	"context"
	"encoding/json"
	"fmt"
	"log/slog"
	"maps"
	"net"
	"net/http"
	"os/exec"
	"slices"
	"strconv"
	"strings"
	"time"
)

func hostListeners(ctx context.Context, network string) (map[int]string, error) {
	out, err := exec.CommandContext(ctx, "ss", "-Hlntpe").Output()
	if err != nil {
		return nil, fmt.Errorf("host ss: %w", err)
	}
	lines := strings.Split(string(out), "\n")
	lines = slices.DeleteFunc(lines, func(s string) bool {
		return strings.Contains(s, "/incus.service") || strings.Contains(s, "/containerd.service") || strings.Contains(s, `("codex",`)
	})
	host, err := Listeners(strings.Join(lines, "\n"))
	if err == nil && network != "" {
		if e := dockerListeners(ctx, network, host); e != nil {
			slog.Warn("Docker discovery", "error", e)
		}
	}
	return host, err
}

type dockerContainer struct {
	Ports []struct {
		PrivatePort int
		Type        string
	}
	NetworkSettings struct {
		Networks map[string]struct{ IPAddress string }
	}
}

func dockerListeners(ctx context.Context, network string, host map[int]string) error {
	ctx, cancel := context.WithTimeout(ctx, 2*time.Second)
	defer cancel()
	client := http.Client{Transport: &http.Transport{DisableKeepAlives: true, DialContext: func(ctx context.Context, _, _ string) (net.Conn, error) {
		return (&net.Dialer{}).DialContext(ctx, "unix", "/var/run/docker.sock")
	}}}
	req, err := http.NewRequestWithContext(ctx, "GET", "http://localhost/containers/json", nil)
	if err != nil {
		return err
	}
	resp, err := client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode != 200 {
		return fmt.Errorf("docker: %s", resp.Status)
	}
	var containers []dockerContainer
	if err = json.NewDecoder(resp.Body).Decode(&containers); err != nil {
		return err
	}
	mergeDocker(host, network, containers)
	return nil
}

func mergeDocker(host map[int]string, network string, containers []dockerContainer) {
	candidates := map[int]string{}
	for _, c := range containers {
		addr := c.NetworkSettings.Networks[network].IPAddress
		ip := net.ParseIP(addr)
		if ip.To4() == nil || !ip.IsPrivate() {
			continue
		}
		for _, p := range c.Ports {
			n := p.PrivatePort
			if p.Type != "tcp" || !valid(n) || host[n] != "" {
				continue
			}
			if prev, ok := candidates[n]; ok && prev != addr {
				candidates[n] = ""
			} else {
				candidates[n] = addr
			}
		}
	}
	for p, addr := range candidates {
		if addr != "" {
			host[p] = addr
		}
	}
}

// Ignore our own listeners before planning either direction.
func (r *Planner) filterProxies(x Container, uuid string, devices Devices, guest, host map[int]string) {
	for name, d := range devices {
		if d["type"] != "proxy" || name != r.name(x, uuid, d) {
			continue
		}
		_, port, _ := net.SplitHostPort(strings.TrimPrefix(d["listen"], "tcp:"))
		p, _ := strconv.Atoi(port)
		if d["bind"] == "container" {
			delete(guest, p)
		} else {
			delete(host, p)
		}
	}
}

func (r *Planner) reverse(x Container, uuid string, devices, next Devices, guest, host map[int]string) []Port {
	var rows []Port
	for _, p := range slices.Sorted(maps.Keys(host)) {
		if x.Forward.reason(p) != "" || guest[p] != "" {
			continue
		}
		key := strconv.Itoa(p)
		d := Device{"type": "proxy", "bind": "container", "listen": "tcp:127.0.0.1:" + key, "connect": "tcp:" + net.JoinHostPort(host[p], key)}
		name := r.name(x, uuid, d)
		status := "pending"
		if maps.Equal(devices[name], d) {
			status = "forwarded"
		} else if devices[name] != nil || r.inherited[name] != nil {
			continue
		}
		next[name] = d
		rows = append(rows, Port{Source: p, Host: p, Address: host[p], Status: status})
	}
	return rows
}
