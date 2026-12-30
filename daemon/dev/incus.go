package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"os/exec"
	"slices"
	"strings"
	"time"
)

type Instance struct {
	Architecture string            `json:"architecture"`
	Config       map[string]string `json:"config"`
	Devices      Devices           `json:"devices"`
	Profiles     []string          `json:"profiles"`
	Description  string            `json:"description"`
	Ephemeral    bool              `json:"ephemeral"`
}
type Detail struct {
	Instance
	Type            string
	Status          string
	ExpandedDevices Devices           `json:"expanded_devices"`
	Expanded        map[string]string `json:"expanded_config"`
	State           struct {
		Network map[string]struct {
			Addresses []struct{ Address, Scope string }
		}
	}
	tag string
}

func (d Detail) ips() []string {
	var ips []string
	for _, n := range d.State.Network {
		for _, a := range n.Addresses {
			if a.Scope == "global" {
				ips = append(ips, a.Address)
			}
		}
	}
	slices.Sort(ips)
	return ips
}

type Incus struct{ client *http.Client }

func localIncus() *Incus {
	return &Incus{&http.Client{Transport: &http.Transport{DialContext: func(ctx context.Context, _, _ string) (net.Conn, error) {
		return (&net.Dialer{}).DialContext(ctx, "unix", "/var/lib/incus/unix.socket")
	}}}}
}
func (a *Incus) request(ctx context.Context, method, path, tag string, body, out any) (string, error) {
	var b bytes.Buffer
	if body != nil {
		if e := json.NewEncoder(&b).Encode(body); e != nil {
			return "", e
		}
	}
	req, e := http.NewRequestWithContext(ctx, method, "http://unix.socket"+path, &b)
	if e != nil {
		return "", e
	}
	req.Header.Set("Content-Type", "application/json")
	if tag != "" {
		req.Header.Set("If-Match", tag)
	}
	res, e := a.client.Do(req)
	if e != nil {
		return "", e
	}
	defer res.Body.Close()
	var reply struct {
		Error, Operation string
		Metadata         json.RawMessage
	}
	if e = json.NewDecoder(io.LimitReader(res.Body, 16<<20)).Decode(&reply); e != nil {
		return "", e
	}
	if res.StatusCode == 404 && method == "GET" && strings.HasPrefix(path, "/1.0/instances/") {
		return "", fmt.Errorf("Incus: %s: %w", reply.Error, os.ErrNotExist)
	}
	if res.StatusCode >= 300 || reply.Error != "" {
		return "", fmt.Errorf("Incus %s: %s", res.Status, reply.Error)
	}
	if res.StatusCode == 202 {
		op, e := url.Parse(reply.Operation)
		if e != nil || !strings.HasPrefix(op.Path, "/1.0/operations/") {
			return "", errors.New("bad operation URL")
		}
		op.Path += "/wait"
		var result struct {
			StatusCode int `json:"status_code"`
			Err        string
		}
		if _, e = a.request(ctx, "GET", op.RequestURI(), "", nil, &result); e != nil {
			return "", e
		}
		if result.StatusCode != 200 {
			return "", fmt.Errorf("Incus operation %d: %s", result.StatusCode, result.Err)
		}
	}
	if out != nil {
		e = json.Unmarshal(reply.Metadata, out)
	}
	return res.Header.Get("ETag"), e
}
func (x Container) path(suffix string) string {
	return "/1.0/instances/" + x.Name + suffix + "?project=" + x.Project
}
func (a *Incus) Get(ctx context.Context, x Container) (Detail, error) {
	var d Detail
	tag, e := a.request(ctx, "GET", x.path("")+"&recursion=1", "", nil, &d)
	if e != nil {
		return d, e
	}
	d.tag = tag
	if d.Type != "container" || d.Config["volatile.uuid"] == "" || tag == "" || !slices.Contains([]string{"", "false", "0", "no", "off"}, strings.ToLower(d.Expanded["security.privileged"])) {
		return d, errors.New("requires unprivileged system container with UUID and ETag")
	}
	return d, nil
}
func (a *Incus) Update(ctx context.Context, x Container, d Detail, next Devices) error {
	d.Devices = next
	_, e := a.request(ctx, "PUT", x.path(""), d.tag, d.Instance, nil)
	return e
}
func (a *Incus) Action(ctx context.Context, x Container, op string) error {
	if !slices.Contains([]string{"start", "stop", "restart"}, op) {
		return errors.New("invalid action")
	}
	d, e := a.Get(ctx, x)
	if e != nil {
		return e
	}
	if d.Ephemeral && op != "start" {
		return errors.New("refusing to stop ephemeral container")
	}
	_, e = a.request(ctx, "PUT", x.path("/state"), "", map[string]any{"action": op, "timeout": 8, "force": false}, nil)
	return e
}

// The Incus client handles Exec's multiplexed WebSockets and exit status.
// Force the local Unix socket even when the user's default remote differs.
func (a *Incus) Scan(ctx context.Context, x Container) (map[int]string, error) {
	cmd := exec.CommandContext(ctx, "/usr/bin/incus", "exec", "--force-local", "--project", x.Project, "-T", "-n", x.Name, "--", "ss", "-Hlnt")
	cmd.WaitDelay = time.Second
	out, e := cmd.StdoutPipe()
	if e != nil {
		return nil, e
	}
	if e = cmd.Start(); e != nil {
		return nil, e
	}
	const limit = 8 << 20
	b, e := io.ReadAll(io.LimitReader(out, limit))
	if e != nil || len(b) == limit {
		out.Close()
		cmd.Process.Kill()
		cmd.Wait()
		return nil, errors.New("incomplete ss output")
	}
	if e = cmd.Wait(); e != nil {
		return nil, fmt.Errorf("Incus Exec ss: %w", e)
	}
	return Listeners(string(b))
}
