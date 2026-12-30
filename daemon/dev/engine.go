package main

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"maps"
	"os"
	"slices"
	"strings"
	"time"
)

type API interface {
	Get(context.Context, Container) (Detail, error)
	Scan(context.Context, Container) (map[int]string, error)
	Update(context.Context, Container, Detail, Devices) error
	Action(context.Context, Container, string) error
}
type View struct {
	Name    string   `json:"name"`
	Project string   `json:"project"`
	User    string   `json:"user"`
	OS      string   `json:"os"`
	IP      []string `json:"ip"`
	Status  string   `json:"status"`
	Auto    bool     `json:"auto"`
	Error   string   `json:"error"`
	Ports   []Port   `json:"ports"`
	Reverse []Port   `json:"reverse_ports,omitempty"`
}
type Snapshot struct {
	V          int    `json:"v"`
	Incus      bool   `json:"incus"`
	Error      string `json:"error"`
	Containers []View `json:"containers"`
}
type failure struct {
	count int
	until time.Time
}

// Engine is owned by the single reconciliation loop. Subscribers only see
// completed snapshots, never its mutable device or grace-period maps.
type Engine struct {
	Registry string
	API      API
	Settings *Settings
	Planner  Planner
	Interval time.Duration
	last     map[string]View
	retry    map[string]failure
	paused   bool
}

func (e *Engine) Action(q Command) error {
	switch q.Op {
	case "auto", "map", "exclude", "restore":
		err := e.Settings.Edit(q)
		if err == nil && q.Op == "auto" && q.Enabled {
			e.paused = false
		}
		return err
	case "start", "stop", "restart":
		c, err := e.Settings.Load()
		if err != nil {
			return err
		}
		for _, x := range c.Containers {
			if x.Enabled && x.Name == q.Name && x.Project == q.Project {
				ctx, cancel := context.WithTimeout(context.Background(), duration(c.General.Timeout))
				defer cancel()
				return e.API.Action(ctx, x, q.Op)
			}
		}
		return errors.New("unknown container")
	case "scan", "cleanup":
		return nil
	}
	return errors.New("unknown operation")
}

// Record only container identities. Never use this file as proof of device
// ownership. Removed entries remain eligible for cleanup across restarts.
func (e *Engine) targets(c *Config, dry bool) (map[string]bool, error) {
	ids := map[string]bool{}
	for _, x := range c.Containers {
		ids[x.id()] = true
	}
	if e.Registry == "" {
		return ids, nil
	}
	data, err := os.ReadFile(e.Registry)
	if err != nil && !os.IsNotExist(err) {
		return nil, err
	}
	var old []string
	if err == nil {
		if err = json.Unmarshal(data, &old); err != nil {
			return nil, err
		}
	}
	for _, id := range old {
		if ids[id] {
			continue
		}
		project, name, _ := strings.Cut(id, "/")
		if !identifier.MatchString(project) || !identifier.MatchString(name) {
			return nil, errors.New("invalid managed container identity")
		}
		c.Containers = append(c.Containers, Container{Project: project, Name: name})
		ids[id] = true
	}
	if !dry && !slices.Equal(old, slices.Sorted(maps.Keys(ids))) {
		return ids, e.saveTargets(ids)
	}
	return ids, nil
}
func (e *Engine) saveTargets(ids map[string]bool) error {
	b, err := json.Marshal(slices.Sorted(maps.Keys(ids)))
	if err != nil {
		return err
	}
	return writeAtomic(e.Registry, b)
}
func (e *Engine) Refresh(q Command) Snapshot {
	snap := Snapshot{V: 1, Containers: []View{}}
	c, err := e.Settings.Load()
	if err != nil {
		snap.Error = err.Error()
		return snap
	}
	configured := len(c.Containers)
	ids, err := e.targets(&c, q.Dry)
	if err != nil {
		snap.Error = err.Error()
		return snap
	}
	e.Interval = duration(c.General.Scan)
	if e.last == nil {
		e.last = map[string]View{}
		e.retry = map[string]failure{}
	}
	if !q.Dry && (q.Op == "cleanup" || q.Op == "scan") {
		e.paused = q.Op == "cleanup"
	}
	planner := &e.Planner
	if q.Dry {
		copy := *planner
		copy.missing = maps.Clone(planner.missing)
		planner = &copy
	}
	planner.Delay = duration(c.General.Delay)
	for i, x := range c.Containers {
		id := x.id()
		old := e.last[id]
		fail := e.retry[id]
		if q.Op == "" && time.Now().Before(fail.until) {
			snap.Containers = append(snap.Containers, old)
			snap.Incus = snap.Incus || old.Status != "Unavailable"
			continue
		}
		v := View{Name: x.Name, Project: x.Project, User: x.User, Auto: x.Auto && x.Enabled && !e.paused, Status: "Unavailable", Ports: old.Ports}
		ctx, cancel := context.WithTimeout(context.Background(), duration(c.General.Timeout))
		clean := !x.Enabled || q.Op == "cleanup" || e.paused && q.Op != "scan"
		err = e.reconcile(ctx, x, &v, planner, clean, q.Dry)
		cancel()
		if i >= configured && !q.Dry && (err == nil || errors.Is(err, os.ErrNotExist)) {
			delete(ids, id)
			delete(e.last, id)
			delete(e.retry, id)
			continue
		}
		if err != nil {
			v.Error = err.Error()
			if !q.Dry {
				if old.Error != v.Error {
					slog.Warn("reconcile", "container", id, "error", err)
				}
				fail.count = min(fail.count+1, 5)
				fail.until = time.Now().Add(min(30*time.Second, e.Interval*(1<<(fail.count-1))))
				e.retry[id] = fail
			}
		} else if !q.Dry {
			delete(e.retry, id)
		}
		if !q.Dry {
			e.last[id] = v
		}
		snap.Incus = snap.Incus || v.Status != "Unavailable"
		if x.Enabled || err != nil {
			snap.Containers = append(snap.Containers, v)
		}
	}
	if !q.Dry && len(ids) < len(c.Containers) {
		if err = e.saveTargets(ids); err != nil {
			snap.Error = err.Error()
		}
	}
	return snap
}
func (e *Engine) reconcile(ctx context.Context, x Container, v *View, r *Planner, clean, dry bool) error {
	d, err := e.API.Get(ctx, x)
	if err != nil {
		return err
	}
	v.Status = d.Status
	if strings.EqualFold(d.Status, "error") {
		v.Status = "Error"
	}
	v.IP = d.ips()
	v.OS = d.Config["image.os"]
	var listeners map[int]string
	if !clean && d.Status == "Running" {
		listeners, err = e.API.Scan(ctx, x)
		if err != nil {
			return err
		}
	} else if !clean && d.Status != "Stopped" {
		return nil
	}
	clean = clean || d.Status == "Stopped"
	var host map[int]string
	if !clean && x.Auto && x.Reverse {
		host, err = hostListeners(ctx, x.DockerNetwork)
		if err != nil {
			return err
		}
	}
	uuid := d.Config["volatile.uuid"]
	r.filterProxies(x, uuid, d.Devices, listeners, host)
	r.inherited = d.ExpandedDevices
	ports, next := r.Plan(x, d.Config["volatile.uuid"], d.Devices, listeners, clean)
	v.Ports = ports
	v.Reverse = r.reverse(x, uuid, d.Devices, next, listeners, host)
	if maps.EqualFunc(d.Devices, next, maps.Equal[Device, Device]) {
		return nil
	}
	if dry {
		for name, dv := range d.Devices {
			if _, ok := next[name]; !ok {
				v.Ports = append(v.Ports, Port{Status: "pending", Reason: "remove " + name + " " + dv["listen"]})
			}
		}
		return nil
	}
	err = e.API.Update(ctx, x, d, next)
	if err != nil {
		for _, ports := range [][]Port{v.Ports, v.Reverse} {
			for i, p := range ports {
				if p.Status == "pending" {
					ports[i].Status = "error"
					ports[i].Reason = err.Error()
					if strings.Contains(strings.ToLower(err.Error()), "address already in use") {
						ports[i].Status = "conflict"
					}
				}
			}
		}
		return err
	}
	slog.Info("devices updated", "container", x.id(), "before", len(d.Devices), "after", len(next))
	for _, ports := range [][]Port{v.Ports, v.Reverse} {
		for i, p := range ports {
			if p.Status == "pending" && p.Reason == "" {
				ports[i].Status = "forwarded"
			}
		}
	}
	return nil
}
