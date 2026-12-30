package main

import (
	"context"
	"errors"
	"os"
	"testing"
	"time"
)

type fakeAPI struct {
	d      Detail
	fail   bool
	writes int
}

func (a *fakeAPI) Get(context.Context, Container) (Detail, error) { return a.d, nil }
func (a *fakeAPI) Scan(context.Context, Container) (map[int]string, error) {
	if a.fail {
		return nil, errors.New("ss failed")
	}
	return map[int]string{3000: "::1"}, nil
}
func (a *fakeAPI) Update(_ context.Context, _ Container, _ Detail, next Devices) error {
	a.writes++
	a.d.Devices = next
	return nil
}
func (a *fakeAPI) Action(context.Context, Container, string) error { return nil }
func TestRecovery(t *testing.T) {
	api := &fakeAPI{d: Detail{Status: "Running"}}
	engine := Engine{API: api, Settings: &Settings{Path: fixture(t)}, Planner: Planner{Available: func(int) bool { return true }}}
	for i := 0; i < 2; i++ {
		engine.Refresh(Command{})
	}
	api.fail = true
	snap := engine.Refresh(Command{})
	if snap.Containers[0].Error == "" || len(snap.Containers[0].Ports) != 1 || api.writes != 1 {
		t.Fatal(snap, api.writes)
	}
	api.fail = false
	engine.Planner.Delay = time.Second
	engine.Refresh(Command{Op: "cleanup", Dry: true})
	if api.writes != 1 {
		t.Fatal("dry run changed devices")
	}
	engine.Refresh(Command{Op: "cleanup"})
	if len(api.d.Devices) != 0 {
		t.Fatal("stale proxy")
	}
}

func TestRemoveContainerFromConfig(t *testing.T) {
	api := &fakeAPI{d: Detail{Status: "Running"}}
	path := fixture(t)
	start := func() *Engine {
		return &Engine{Registry: path + ".state", API: api, Settings: &Settings{Path: path}, Planner: Planner{Available: func(int) bool { return true }}}
	}
	start().Refresh(Command{})
	if len(api.d.Devices) != 1 {
		t.Fatal("no forward")
	}
	if err := os.WriteFile(path, []byte("containers = []\n"), 0600); err != nil {
		t.Fatal(err)
	}
	start().Refresh(Command{})
	if len(api.d.Devices) != 0 {
		t.Fatal("orphaned proxy")
	}
}
