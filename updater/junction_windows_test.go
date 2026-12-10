//go:build windows

package main

import (
	"os/exec"
	"path/filepath"
	"testing"
)

func TestRejectWindowsJunction(t *testing.T) {
	addons := testAddons(t)
	target := filepath.Join(addons, "CowCraft")
	outside := t.TempDir()
	// Creation only, within two testing-owned temporary directories. The actual
	// installer must reject this reparse point without touching its destination.
	if b, e := exec.Command("cmd", "/c", "mklink", "/J", target, outside).CombinedOutput(); e != nil {
		t.Skipf("junction creation unavailable: %v %s", e, b)
	}
	if _, e := installDetailed(testPackage(t, "1.0.1", false, nil), addons, "1.0.1"); e == nil {
		t.Fatal("accepted a junction target")
	}
}
