package main

import (
	"archive/zip"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"reflect"
	"regexp"
	"strings"
	"time"
)

type packageManifest struct {
	Schema   int               `json:"schema"`
	Version  string            `json:"version"`
	Files    map[string]string `json:"files"`
	LoadList []string          `json:"load_list"`
}
type installResult struct {
	Files      int
	Backup     string
	Restart    bool
	Activation string
}

var renamePath = os.Rename // injected only by isolated rollback tests

func noReparse(path string) error {
	abs, err := filepath.Abs(path)
	if err != nil {
		return err
	}
	for cur := abs; ; cur = filepath.Dir(cur) {
		st, e := os.Lstat(cur)
		if e != nil && !os.IsNotExist(e) {
			return e
		}
		if e == nil && (st.Mode()&os.ModeSymlink != 0 || isReparse(cur)) {
			return fmt.Errorf("reparse/symlink path refused: %s", cur)
		}
		if filepath.Dir(cur) == cur {
			break
		}
	}
	return nil
}
func validateAddons(path string) (string, error) {
	abs, err := filepath.Abs(path)
	if err != nil {
		return "", err
	}
	abs = filepath.Clean(abs)
	if !strings.EqualFold(filepath.Base(abs), "AddOns") || !strings.EqualFold(filepath.Base(filepath.Dir(abs)), "Interface") || !strings.EqualFold(filepath.Base(filepath.Dir(filepath.Dir(abs))), "_forever_") {
		return "", errors.New("select the actual _forever_/Interface/AddOns directory")
	}
	if err = noReparse(abs); err != nil {
		return "", err
	}
	exe := filepath.Join(filepath.Dir(filepath.Dir(abs)), "Wow.exe")
	st, err := os.Stat(exe)
	if err != nil || !st.Mode().IsRegular() {
		return "", errors.New("Forever Wow.exe is missing")
	}
	if err = noReparse(exe); err != nil {
		return "", err
	}
	st, err = os.Stat(abs)
	if err != nil || !st.IsDir() {
		return "", errors.New("AddOns directory is missing")
	}
	return abs, nil
}
func safeName(name string) bool {
	return name != "" && name == filepath.Base(name) && !strings.ContainsAny(name, "\\/:\x00") && name != "." && name != ".." && !strings.HasSuffix(name, ".") && !strings.HasSuffix(name, " ") &&
		(strings.HasSuffix(name, ".lua") || name == "CowCraft.toc" || name == "README.md" || name == "manifest.json")
}
func digest(data []byte) string { s := sha256.Sum256(data); return hex.EncodeToString(s[:]) }
func loadList(toc []byte) []string {
	out := []string{}
	for _, line := range strings.Split(strings.ReplaceAll(string(toc), "\r", ""), "\n") {
		line = strings.TrimSpace(line)
		if strings.HasSuffix(line, ".lua") {
			out = append(out, line)
		}
	}
	return out
}
func tocVersion(data []byte) string {
	m := regexp.MustCompile(`(?m)^##\s*Version:\s*([^\s]+)`).FindSubmatch(data)
	if len(m) > 1 {
		return string(m[1])
	}
	return ""
}
func readPackage(path, expected string) (map[string][]byte, packageManifest, error) {
	var manifest packageManifest
	z, err := zip.OpenReader(path)
	if err != nil {
		return nil, manifest, err
	}
	defer z.Close()
	files := map[string][]byte{}
	fold := map[string]bool{}
	var size uint64
	for _, f := range z.File {
		if f.Name == "CowCraft/" && f.FileInfo().IsDir() {
			continue
		}
		if !strings.HasPrefix(f.Name, "CowCraft/") || f.FileInfo().IsDir() || f.Mode()&os.ModeSymlink != 0 {
			return nil, manifest, fmt.Errorf("unsafe package entry %q", f.Name)
		}
		name := strings.TrimPrefix(f.Name, "CowCraft/")
		lower := strings.ToLower(name)
		if !safeName(name) || fold[lower] {
			return nil, manifest, errors.New("unsafe or duplicate addon filename")
		}
		fold[lower] = true
		size += f.UncompressedSize64
		if size > 64<<20 || f.UncompressedSize64 > 16<<20 {
			return nil, manifest, errors.New("addon package exceeds validated size limits")
		}
		r, e := f.Open()
		if e != nil {
			return nil, manifest, e
		}
		b, e := io.ReadAll(io.LimitReader(r, 16<<20+1))
		r.Close()
		if e != nil {
			return nil, manifest, e
		}
		if len(b) > 16<<20 {
			return nil, manifest, errors.New("decompressed runtime file exceeds limit")
		}
		files[name] = b
	}
	if err = json.Unmarshal(files["manifest.json"], &manifest); err != nil {
		return nil, manifest, errors.New("package manifest missing/invalid")
	}
	if manifest.Schema != 1 || !regexp.MustCompile(`^\d+\.\d+\.\d+$`).MatchString(manifest.Version) || len(manifest.Files)+1 != len(files) {
		return nil, manifest, errors.New("package manifest file set invalid")
	}
	for name, hash := range manifest.Files {
		b, ok := files[name]
		if !ok || !safeName(name) || name == "manifest.json" || digest(b) != hash {
			return nil, manifest, fmt.Errorf("manifest/hash mismatch: %s", name)
		}
	}
	if tocVersion(files["CowCraft.toc"]) != manifest.Version || (expected != "" && expected != manifest.Version) {
		return nil, manifest, errors.New("release/TOC/manifest versions differ")
	}
	re := regexp.MustCompile(`(?m)^ns\.VERSION\s*=\s*"([^"]+)"`)
	m := re.FindSubmatch(files["Version.lua"])
	if len(m) < 2 || string(m[1]) != manifest.Version {
		return nil, manifest, errors.New("Version.lua differs from package version")
	}
	list := loadList(files["CowCraft.toc"])
	if len(list) == 0 || !reflect.DeepEqual(list, manifest.LoadList) {
		return nil, manifest, errors.New("TOC load list differs from manifest")
	}
	loaded := map[string]bool{}
	for _, name := range list {
		if loaded[name] || !strings.HasSuffix(name, ".lua") {
			return nil, manifest, errors.New("duplicate/invalid TOC module")
		}
		loaded[name] = true
		if _, ok := files[name]; !ok {
			return nil, manifest, fmt.Errorf("TOC module missing: %s", name)
		}
	}
	for name := range files {
		if strings.HasSuffix(name, ".lua") && !loaded[name] {
			return nil, manifest, errors.New("runtime module omitted from TOC")
		}
	}
	return files, manifest, nil
}
func folderHashes(path string) (map[string]string, error) {
	out := map[string]string{}
	err := filepath.WalkDir(path, func(p string, d os.DirEntry, e error) error {
		if e != nil {
			return e
		}
		if err := noReparse(p); err != nil {
			return err
		}
		if d.IsDir() {
			return nil
		}
		rel, e := filepath.Rel(path, p)
		if e != nil {
			return e
		}
		// Never read private/saved files even if a mistaken installation contains them.
		if strings.HasPrefix(strings.ToLower(d.Name()), ".env") || strings.Contains(strings.ToLower(rel), "savedvariables") {
			return errors.New("private/saved file found in addon; installation stopped")
		}
		info, e := d.Info()
		if e != nil {
			return e
		}
		if !info.Mode().IsRegular() {
			return errors.New("non-regular addon file")
		}
		b, e := os.ReadFile(p)
		if e != nil {
			return e
		}
		out[filepath.ToSlash(rel)] = digest(b)
		return nil
	})
	return out, err
}
func verifyFolder(path string, files map[string][]byte) error {
	hashes, err := folderHashes(path)
	if err != nil {
		return err
	}
	if len(hashes) != len(files) {
		return errors.New("installed file set mismatch")
	}
	for name, b := range files {
		if hashes[name] != digest(b) {
			return fmt.Errorf("installed checksum mismatch: %s", name)
		}
	}
	return nil
}
func installDetailed(zipPath, addons, expected string) (installResult, error) {
	result := installResult{}
	abs, err := validateAddons(addons)
	if err != nil {
		return result, err
	}
	files, manifest, err := readPackage(zipPath, expected)
	if err != nil {
		return result, err
	}
	target := filepath.Join(abs, addonName)
	if err = noReparse(target); err != nil {
		return result, err
	}
	oldHashes := map[string]string{}
	var oldTOC []byte
	if exists(target) {
		oldHashes, err = folderHashes(target)
		if err != nil {
			return result, err
		}
		oldTOC, err = os.ReadFile(filepath.Join(target, "CowCraft.toc"))
		if err != nil {
			return result, err
		}
	}
	root := filepath.Join(filepath.Dir(filepath.Dir(abs)), "CowCraftBackups")
	if err = noReparse(root); err != nil {
		return result, err
	}
	if err = os.MkdirAll(root, 0700); err != nil {
		return result, err
	}
	work, err := os.MkdirTemp(root, "CowCraft-"+manifest.Version+"-")
	if err != nil {
		return result, err
	}
	stage, backup := filepath.Join(work, "staged"), filepath.Join(work, "previous")
	if err = os.Mkdir(stage, 0755); err != nil {
		return result, err
	}
	for name, b := range files {
		if err = os.WriteFile(filepath.Join(stage, name), b, 0644); err != nil {
			return result, err
		}
	}
	if err = verifyFolder(stage, files); err != nil {
		return result, err
	}
	checkpoint, _ := json.MarshalIndent(map[string]interface{}{"created": time.Now().UTC(), "previous_version": tocVersion(oldTOC), "new_version": manifest.Version, "previous_hashes": oldHashes}, "", "  ")
	if err = os.WriteFile(filepath.Join(work, "checkpoint.json"), checkpoint, 0600); err != nil {
		return result, err
	}
	// Check again immediately before any mutation of the active addon.
	if _, err = validateAddons(abs); err != nil {
		return result, err
	}
	if err = noReparse(target); err != nil {
		return result, err
	}
	for _, path := range []string{root, work, stage} {
		if e := noReparse(path); e != nil {
			return result, e
		}
	}
	hadOld := exists(target)
	if hadOld {
		hashes, e := folderHashes(target)
		if e != nil || !reflect.DeepEqual(hashes, oldHashes) {
			return result, errors.New("existing addon changed during staging")
		}
		if err = renamePath(target, backup); err != nil {
			return result, err
		}
		result.Backup = backup
	}
	ownsTarget := false
	rollback := func(cause error) (installResult, error) {
		if exists(target) && !ownsTarget {
			return result, fmt.Errorf("target appeared during swap; retained old backup at %s: %w", backup, cause)
		}
		if ownsTarget && exists(target) {
			if e := renamePath(target, filepath.Join(work, "failed-install")); e != nil {
				return result, fmt.Errorf("install failed (%v); rollback blocked, backup at %s: %w", cause, backup, e)
			}
		}
		if hadOld {
			if e := renamePath(backup, target); e != nil {
				return result, fmt.Errorf("install failed (%v); restore retained backup %s: %w", cause, backup, e)
			}
		}
		return result, fmt.Errorf("installation stopped and prior addon restored: %w", cause)
	}
	if err = renamePath(stage, target); err != nil {
		return rollback(err)
	}
	ownsTarget = true
	if err = verifyFolder(target, files); err != nil {
		return rollback(err)
	}
	if hadOld {
		hashes, e := folderHashes(backup)
		if e != nil || !reflect.DeepEqual(hashes, oldHashes) {
			return rollback(errors.New("retained backup verification failed"))
		}
	}
	result.Files = len(files)
	result.Restart = !hadOld || !reflect.DeepEqual(loadList(oldTOC), manifest.LoadList)
	result.Activation = "/reload is sufficient: loaded Lua file list is unchanged."
	if result.Restart {
		result.Activation = "Full WoW restart required: new installation or changed TOC load list."
	}
	verified, _ := json.MarshalIndent(map[string]interface{}{"version": manifest.Version, "installed_hashes": func() map[string]string { h, _ := folderHashes(target); return h }(), "backup": result.Backup, "activation": result.Activation}, "", "  ")
	if err = os.WriteFile(filepath.Join(work, "verified.json"), verified, 0600); err != nil {
		return result, fmt.Errorf("addon verified, but install receipt could not be saved: %w", err)
	}
	return result, nil
}
func install(path, addons string) (int, error) {
	r, e := installDetailed(path, addons, "")
	return r.Files, e
}
func verifyDownload(path string, size int64, hash string) error {
	b, e := os.ReadFile(path)
	if e != nil {
		return e
	}
	if int64(len(b)) != size || !strings.HasPrefix(hash, "sha256:") || digest(b) != strings.TrimPrefix(hash, "sha256:") {
		return errors.New("GitHub asset size or SHA256 mismatch")
	}
	return nil
}
