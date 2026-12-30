package main

import (
	"encoding/json"
	"maps"
	"testing"
)

func TestReverseLifecycle(t *testing.T) {
	x := Container{Auto: true, Forward: Policy{Min: 1024, Max: 65535, Exclude: []int{8443}}}
	r := Planner{Available: func(int) bool { return true }}
	host := map[int]string{3000: "127.0.0.1", 8443: "127.0.0.1", 6379: "172.19.0.4"}
	guest := map[int]string{3000: "127.0.0.1"}
	devices := Devices{}
	if rows := r.reverse(x, "id", nil, devices, guest, host); len(rows) != 1 || rows[0].Source != 6379 {
		t.Fatal(rows)
	}
	guest[6379] = "127.0.0.1"
	r.filterProxies(x, "id", devices, guest, host)
	if guest[6379] != "" {
		t.Fatal("reverse listener fed back into guest scan")
	}
	_, next := r.Plan(x, "id", devices, nil, false)
	if len(next) != 0 {
		t.Fatal("stale reverse device retained")
	}
	rows := r.reverse(x, "id", devices, next, guest, host)
	if len(rows) != 1 || rows[0].Status != "forwarded" || !maps.EqualFunc(devices, next, maps.Equal[Device, Device]) {
		t.Fatal(rows, next)
	}
}

func TestDockerConflicts(t *testing.T) {
	var containers []dockerContainer
	if err := json.Unmarshal([]byte(`[
 {"NetworkSettings":{"Networks":{"dev":{"IPAddress":"172.19.0.3"}}},"Ports":[{"PrivatePort":3000,"Type":"tcp"},{"PrivatePort":3306,"Type":"tcp"},{"PrivatePort":6379,"Type":"tcp"}]},
 {"NetworkSettings":{"Networks":{"dev":{"IPAddress":"172.19.0.4"}}},"Ports":[{"PrivatePort":3000,"Type":"tcp"}]}
 ]`), &containers); err != nil {
		t.Fatal(err)
	}
	host := map[int]string{3306: "127.0.0.1"}
	mergeDocker(host, "dev", containers)
	if !maps.Equal(host, map[int]string{3306: "127.0.0.1", 6379: "172.19.0.3"}) {
		t.Fatal(host)
	}
}
