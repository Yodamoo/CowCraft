package main

import (
	"archive/zip"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func testAddons(t *testing.T) string {
	t.Helper()
	root := filepath.Join(t.TempDir(), "_forever_")
	addons := filepath.Join(root, "Interface", "AddOns")
	if e := os.MkdirAll(addons, 0755); e != nil {
		t.Fatal(e)
	}
	if e := os.WriteFile(filepath.Join(root, "Wow.exe"), []byte("synthetic client marker"), 0644); e != nil {
		t.Fatal(e)
	}
	return addons
}
func testPackage(t *testing.T, version string, extra bool, mutate func(map[string][]byte)) string {
	t.Helper()
	toc := "## Version: " + version + "\nCore.lua\nVersion.lua\n"
	if extra {
		toc += "New.lua\n"
	}
	files := map[string][]byte{"CowCraft.toc": []byte(toc), "Core.lua": []byte("local _,ns=...\n"), "Version.lua": []byte("ns.VERSION = \"" + version + "\"\n")}
	if extra {
		files["New.lua"] = []byte("local _,ns=...\n")
	}
	m := packageManifest{Schema: 1, Version: version, Files: map[string]string{}, LoadList: loadList(files["CowCraft.toc"])}
	for name, b := range files {
		m.Files[name] = digest(b)
	}
	files["manifest.json"], _ = json.Marshal(m)
	if mutate != nil {
		mutate(files)
	}
	path := filepath.Join(t.TempDir(), "addon.zip")
	f, e := os.Create(path)
	if e != nil {
		t.Fatal(e)
	}
	z := zip.NewWriter(f)
	for name, b := range files {
		w, e := z.Create("CowCraft/" + name)
		if e != nil {
			t.Fatal(e)
		}
		if _, e = w.Write(b); e != nil {
			t.Fatal(e)
		}
	}
	z.Close()
	f.Close()
	return path
}
func TestInstallVerifiedBackupAndActivation(t *testing.T) {
	addons := testAddons(t)
	p := testPackage(t, "1.0.1", false, nil)
	first, e := installDetailed(p, addons, "1.0.1")
	if e != nil || !first.Restart {
		t.Fatalf("fresh install: %+v %v", first, e)
	}
	old, e := folderHashes(filepath.Join(addons, "CowCraft"))
	if e != nil {
		t.Fatal(e)
	}
	second, e := installDetailed(testPackage(t, "1.0.2", false, nil), addons, "1.0.2")
	if e != nil || second.Restart || second.Backup == "" {
		t.Fatalf("reload: %+v %v", second, e)
	}
	if strings.HasPrefix(second.Backup, addons+string(os.PathSeparator)) {
		t.Fatal("backup inside AddOns")
	}
	b, _ := folderHashes(second.Backup)
	if len(b) != len(old) {
		t.Fatal("backup lost files")
	}
	for n, h := range old {
		if b[n] != h {
			t.Fatal("backup hash mismatch")
		}
	}
	third, e := installDetailed(testPackage(t, "1.0.3", true, nil), addons, "1.0.3")
	if e != nil || !third.Restart {
		t.Fatalf("new load list: %+v %v", third, e)
	}
}
func TestRejectPackagesBeforeMutation(t *testing.T) {
	for name, mutation := range map[string]func(map[string][]byte){
		"duplicate load": func(f map[string][]byte) {
			f["CowCraft.toc"] = append(f["CowCraft.toc"], []byte("Core.lua\n")...)
			var m packageManifest
			json.Unmarshal(f["manifest.json"], &m)
			m.Files["CowCraft.toc"] = digest(f["CowCraft.toc"])
			m.LoadList = loadList(f["CowCraft.toc"])
			f["manifest.json"], _ = json.Marshal(m)
		},
		"unloaded runtime": func(f map[string][]byte) {
			f["Unused.lua"] = []byte("-- synthetic\n")
			var m packageManifest
			json.Unmarshal(f["manifest.json"], &m)
			m.Files["Unused.lua"] = digest(f["Unused.lua"])
			f["manifest.json"], _ = json.Marshal(m)
		},
		"missing module":   func(f map[string][]byte) { delete(f, "Core.lua") },
		"bad hash":         func(f map[string][]byte) { f["Core.lua"] = []byte("tampered") },
		"missing manifest": func(f map[string][]byte) { delete(f, "manifest.json") },
		"traversal":        func(f map[string][]byte) { f["../escape.lua"] = []byte("bad") },
		"case collision":   func(f map[string][]byte) { f["core.lua"] = []byte("bad") },
		"private file":     func(f map[string][]byte) { f[".env"] = []byte("synthetic forbidden file") },
		"version":          func(f map[string][]byte) { f["Version.lua"] = []byte(`ns.VERSION = "9.9.9"`) },
	} {
		t.Run(name, func(t *testing.T) {
			addons := testAddons(t)
			if _, e := installDetailed(testPackage(t, "1.0.1", false, nil), addons, "1.0.1"); e != nil {
				t.Fatal(e)
			}
			before, _ := folderHashes(filepath.Join(addons, "CowCraft"))
			if _, e := installDetailed(testPackage(t, "1.0.2", false, mutation), addons, "1.0.2"); e == nil {
				t.Fatal("accepted invalid archive")
			}
			after, _ := folderHashes(filepath.Join(addons, "CowCraft"))
			for n, h := range before {
				if after[n] != h {
					t.Fatal("active addon changed")
				}
			}
		})
	}
}
func TestSwapFailureRestoresOld(t *testing.T) {
	addons := testAddons(t)
	if _, e := installDetailed(testPackage(t, "1.0.1", false, nil), addons, "1.0.1"); e != nil {
		t.Fatal(e)
	}
	realRename := renamePath
	defer func() { renamePath = realRename }()
	calls := 0
	renamePath = func(a, b string) error {
		calls++
		if calls == 2 {
			return errors.New("injected swap failure")
		}
		return realRename(a, b)
	}
	if _, e := installDetailed(testPackage(t, "1.0.2", false, nil), addons, "1.0.2"); e == nil {
		t.Fatal("missing injected error")
	}
	if installedVersion(addons) != "1.0.1" {
		t.Fatal("rollback did not restore old version")
	}
}
func TestRejectTargetAndDigest(t *testing.T) {
	addons := testAddons(t)
	if _, e := validateAddons(filepath.Dir(addons)); e == nil {
		t.Fatal("accepted wrong folder")
	}
	os.Remove(filepath.Join(filepath.Dir(filepath.Dir(addons)), "Wow.exe"))
	if _, e := validateAddons(addons); e == nil {
		t.Fatal("accepted fake edition folder")
	}
	path := testPackage(t, "1.0.1", false, nil)
	b, _ := os.ReadFile(path)
	if e := verifyDownload(path, int64(len(b)), "sha256:"+digest(b)); e != nil {
		t.Fatal(e)
	}
	if e := verifyDownload(path, int64(len(b)), "sha256:bad"); e == nil {
		t.Fatal("accepted bad asset digest")
	}
}
func TestRejectSymlinkAncestor(t *testing.T) {
	addons := testAddons(t)
	target := filepath.Join(addons, "CowCraft")
	if e := os.Symlink(t.TempDir(), target); e != nil {
		t.Skip("OS does not permit symlinks for this account")
	}
	if _, e := installDetailed(testPackage(t, "1.0.1", false, nil), addons, "1.0.1"); e == nil {
		t.Fatal("followed addon symlink")
	}
}

func TestPostSwapVerificationRollsBack(t *testing.T) {
	addons := testAddons(t)
	if _, e := installDetailed(testPackage(t, "1.0.1", false, nil), addons, "1.0.1"); e != nil {
		t.Fatal(e)
	}
	real := renamePath
	defer func() { renamePath = real }()
	calls := 0
	renamePath = func(a, b string) error {
		calls++
		e := real(a, b)
		if e == nil && calls == 2 {
			_ = os.WriteFile(filepath.Join(b, "Core.lua"), []byte("injected corruption"), 0644)
		}
		return e
	}
	if _, e := installDetailed(testPackage(t, "1.0.2", false, nil), addons, "1.0.2"); e == nil {
		t.Fatal("accepted post-swap corruption")
	}
	if installedVersion(addons) != "1.0.1" {
		t.Fatal("old version not restored after checksum failure")
	}
}
func TestExistingLegacyStageNamesPreserved(t *testing.T) {
	addons := testAddons(t)
	for _, n := range []string{"CowCraft.new", "CowCraft.old"} {
		if e := os.WriteFile(filepath.Join(addons, n), []byte("do not replace"), 0644); e != nil {
			t.Fatal(e)
		}
	}
	if _, e := installDetailed(testPackage(t, "1.0.1", false, nil), addons, "1.0.1"); e != nil {
		t.Fatal(e)
	}
	for _, n := range []string{"CowCraft.new", "CowCraft.old"} {
		b, e := os.ReadFile(filepath.Join(addons, n))
		if e != nil || string(b) != "do not replace" {
			t.Fatal("unrelated collision path changed")
		}
	}
}
