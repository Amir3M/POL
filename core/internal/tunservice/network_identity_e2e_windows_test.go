//go:build windows && e2e

package tunservice

import (
	"context"
	"fmt"
	"net"
	"os/exec"
	"strings"
	"testing"
	"time"

	singtun "github.com/sagernet/sing-tun"
	"golang.org/x/sys/windows"

	"github.com/armanlife/arman-vpn-client/core/internal/tunapi"
	"github.com/armanlife/arman-vpn-client/core/internal/tunstack"
)

// Run on a disposable Windows runner. Open creates the real Wintun adapter.
// Leaving the session unrouted avoids installing default routes or WFP filters.
func TestWindowsNetworkIdentity(t *testing.T) {
	const current = "AMiR VPN"
	const previous = "Arman VPN"
	interfaces, err := net.Interfaces()
	if err != nil {
		t.Fatal(err)
	}
	for _, iface := range interfaces {
		if strings.EqualFold(iface.Name, previous) || strings.EqualFold(iface.Name, current) {
			t.Fatalf("refusing to test over existing adapter %q", iface.Name)
		}
	}

	// Reproduce the adapter identity created by 1.0.5. Windows can retain
	// the network profile for that GUID after its adapter is closed.
	legacy := NewServer(Config{})
	legacy.openDevice = func(cfg tunstack.Config) (device, error) {
		cfg.Name = previous
		originalType := singtun.TunnelType
		singtun.TunnelType = previous
		defer func() { singtun.TunnelType = originalType }()
		return tunstack.Open(cfg)
	}
	oldID := inspectWindowsNetwork(t, legacy, previous)
	server := NewServer(Config{})
	newID := inspectWindowsNetwork(t, server, current)
	if newID == oldID {
		t.Fatal("the current adapter reused the previous network identity")
	}
	if reopened := inspectWindowsNetwork(t, server, current); reopened != newID {
		t.Fatalf("the adapter GUID changed on reconnect: %v -> %v", newID, reopened)
	}
}

func inspectWindowsNetwork(t *testing.T, server *Server, want string) windows.GUID {
	t.Helper()
	session, err := newSession(server, nil, "", tunapi.Protocol, tunapi.Message{Proxy: "127.0.0.1:10810"})
	if err != nil {
		t.Fatal(err)
	}
	defer session.close()

	_, index, luid := session.iface()
	row := windows.MibIfRow2{InterfaceLuid: luid}
	if err := windows.GetIfEntry2Ex(windows.MibIfEntryNormal, &row); err != nil {
		t.Fatal(err)
	}
	alias := windows.UTF16ToString(row.Alias[:])
	description := windows.UTF16ToString(row.Description[:])
	t.Logf("Windows adapter %d: alias=%q description=%q GUID=%v", index, alias, description, row.InterfaceGuid)
	if alias != want || !strings.HasPrefix(description, want+" Tunnel") {
		t.Fatalf("incorrect Windows network adapter identity for %q", want)
	}

	// NLM may expose no network profile for an interface without a default
	// route on Server Core. Query it independently from the adapter name.
	// Use a single PowerShell process and allow NLA time to classify it.
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	query := fmt.Sprintf(`$ErrorActionPreference = 'Stop'
foreach ($attempt in 1..8) {
  $profile = Get-NetConnectionProfile | Where-Object InterfaceIndex -eq %d
  if ($profile -and $profile.Name -notin 'Identifying...', 'Unidentified network') { break }
  Start-Sleep -Seconds 1
}
$profile.Name`, index)
	output, err := exec.CommandContext(ctx, "powershell.exe", "-NoProfile", "-NonInteractive", "-Command", query).CombinedOutput()
	if err != nil {
		t.Fatalf("reading Windows network profile: %v: %s", err, output)
	}
	profile := strings.TrimSpace(string(output))
	t.Logf("Windows network profile for %q: %q", want, profile)
	t.Run(want+"/NetworkListProfile", func(t *testing.T) {
		if profile == "" || profile == "Unidentified network" || profile == "Identifying..." {
			t.Skipf("NLM did not classify this unrouted adapter on the hosted runner (observed %q)", profile)
		}
		if profile != want {
			t.Fatalf("Windows network profile = %q, want %q", profile, want)
		}
	})
	return row.InterfaceGuid
}
