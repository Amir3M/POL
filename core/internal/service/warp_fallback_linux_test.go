//go:build linux

package service

import (
	"context"
	"errors"
	"io"
	"os/exec"
	"path/filepath"
	"testing"
	"time"

	"github.com/armanlife/arman-vpn-client/core/internal/proxy"
	"github.com/armanlife/arman-vpn-client/core/internal/resolver"
	"github.com/armanlife/arman-vpn-client/core/internal/warp"
)

// Exercise the production connection retry and socket routing with a local
// engine fixture. It accepts a single reserved test destination and echoes
// application bytes without contacting Mozilla, Cloudflare or external DNS.
func TestWarpFallbackCarriesLoopbackTraffic(t *testing.T) {
	if _, err := exec.LookPath("python3"); err != nil {
		t.Skip("the local SOCKS5 fixture requires python3")
	}
	d := newTestDaemon(t)
	fixture, err := filepath.Abs("testdata/warp-echo.py")
	if err != nil {
		t.Fatal(err)
	}
	warp.SetBinary(fixture)
	t.Cleanup(func() {
		dropWarp(d.config().Network)
		warp.SetBinary("")
	})

	attempts := 0
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	_, err = d.connectWithWarp(ctx, func() (*proxy.Controller, error) {
		attempts++
		switch attempts {
		case 1:
			if resolver.UpstreamProxy() != "" || warp.Default.Address() != "" {
				t.Fatal("expected a direct attempt before WARP starts")
			}
			return nil, errors.New("simulated direct connection failure")
		case 2:
			if !warpActive.Load() || !warp.Default.Ready() || resolver.UpstreamProxy() != warp.Default.Address() {
				t.Fatal("retry must go through the running WARP engine")
			}
		default:
			t.Fatalf("unexpected connection attempt %d", attempts)
		}
		conn, err := resolver.Dial(ctx, "tcp", "echo.invalid:443")
		if err != nil {
			return nil, err
		}
		defer conn.Close()
		deadline, _ := ctx.Deadline()
		if err := conn.SetDeadline(deadline); err != nil {
			return nil, err
		}
		if _, err := io.WriteString(conn, "probe\n"); err != nil {
			return nil, err
		}
		const want = "fixture: probe\n"
		reply := make([]byte, len(want))
		if _, err := io.ReadFull(conn, reply); err != nil {
			return nil, err
		}
		if string(reply) != want {
			t.Fatalf("unexpected data from SOCKS5 fixture: %q", reply)
		}
		return nil, nil
	})
	if err != nil || attempts != 2 {
		t.Fatalf("fallback attempts=%d err=%v", attempts, err)
	}
}
