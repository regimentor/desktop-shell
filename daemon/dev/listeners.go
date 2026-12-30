package main

import (
	"fmt"
	"net"
	"strconv"
	"strings"
)

// Listeners accepts ss -Hlnt. Prefer explicit loopback over wildcard and
// IPv4 over IPv6 at equal priority. Never follow an arbitrary guest address.
func Listeners(output string) (map[int]string, error) {
	result := map[int]string{}
	priority := map[int]int{}
	for _, line := range strings.Split(output, "\n") {
		f := strings.Fields(line)
		if len(f) == 0 {
			continue
		}
		if len(f) < 5 || f[0] != "LISTEN" {
			return nil, fmt.Errorf("invalid ss record")
		}
		host, port, e := net.SplitHostPort(f[3])
		if e != nil {
			return nil, e
		}
		p, e := strconv.Atoi(port)
		if e != nil || p < 1 || p > 65535 {
			return nil, fmt.Errorf("invalid ss port")
		}
		host, _, _ = strings.Cut(host, "%")
		rank := 1
		switch host {
		case "*", "::":
			host = "::1"
		case "0.0.0.0":
			host = "127.0.0.1"
			rank = 2
		default:
			ip := net.ParseIP(host)
			if ip == nil {
				return nil, fmt.Errorf("invalid ss address")
			}
			if !ip.IsLoopback() {
				continue
			}
			rank = 3
			if ip.To4() != nil {
				rank = 4
			}
			if host == "127.0.0.1" {
				rank = 5
			}
		}
		if rank > priority[p] || rank == priority[p] && host < result[p] {
			result[p] = host
			priority[p] = rank
		}
	}
	return result, nil
}
