// CowCraft Updater: installs and updates the CowCraft add-on for WoW: Forever.
// core.go holds the shared logic; gui_windows.go is the Windows app, cli_other.go a console
// version used for testing on other systems.
//
// It finds your World of Warcraft _forever_ AddOns folder (or asks you once and remembers it),
// checks the latest CowCraft release on GitHub, and installs it if yours is missing or older.
// It only ever touches the AddOns\CowCraft folder. Your settings (WTF\...\CowCraft.lua) are not touched.
package main

import (
	"archive/zip"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"
)

const (
	repo      = "Yodamoo/CowCraft"
	addonName = "CowCraft"
)

var version = "dev" // set at build time: -ldflags "-X main.version=1.0.0"

type config struct {
	AddOnsDir   string    `json:"addonsDir"`
	KeepInTray  bool      `json:"keepInTray"`
	AutoInstall bool      `json:"autoInstall"`
	StartWithWin bool     `json:"startWithWindows"`
	CheckHours  int       `json:"checkHours"`
	LastCheck   time.Time `json:"lastCheck"`
	TrayHintSeen bool     `json:"trayHintSeen"`
}

var cfgMu sync.Mutex

func configPath() string {
	dir := os.Getenv("APPDATA")
	if dir == "" {
		dir, _ = os.UserConfigDir()
	}
	return filepath.Join(dir, "CowCraftUpdater", "config.json")
}

func loadConfig() config {
	var c config
	b, err := os.ReadFile(configPath())
	if err == nil {
		_ = json.Unmarshal(b, &c)
	}
	return c
}

func saveConfig(c config) {
	p := configPath()
	_ = os.MkdirAll(filepath.Dir(p), 0o755)
	b, _ := json.MarshalIndent(c, "", "  ")
	_ = os.WriteFile(p, b, 0o644)
}

func exists(p string) bool { _, err := os.Stat(p); return err == nil }

// turn whatever folder the user picked into ...\_forever_\Interface\AddOns
func normalize(p string) (string, bool) {
	p = filepath.Clean(strings.Trim(strings.TrimSpace(p), `"`))
	cands := []string{
		p,
		filepath.Join(p, "AddOns"),
		filepath.Join(p, "Interface", "AddOns"),
		filepath.Join(p, "_forever_", "Interface", "AddOns"),
		filepath.Join(p, "World of Warcraft", "_forever_", "Interface", "AddOns"),
	}
	for _, c := range cands {
		if strings.EqualFold(filepath.Base(c), "AddOns") && exists(c) && strings.Contains(strings.ToLower(c), "_forever_") {
			return c, true
		}
	}
	// a _forever_ folder without Interface\AddOns yet: create it
	for _, f := range []string{p, filepath.Join(p, "_forever_"), filepath.Join(p, "World of Warcraft", "_forever_")} {
		if strings.EqualFold(filepath.Base(f), "_forever_") && exists(f) {
			a := filepath.Join(f, "Interface", "AddOns")
			if os.MkdirAll(a, 0o755) == nil {
				return a, true
			}
		}
	}
	return "", false
}

// install path from the Windows registry (Blizzard writes it there)
func registryWoW() []string {
	var out []string
	keys := []string{
		`HKLM\SOFTWARE\WOW6432Node\Blizzard Entertainment\World of Warcraft`,
		`HKLM\SOFTWARE\Blizzard Entertainment\World of Warcraft`,
	}
	re := regexp.MustCompile(`InstallPath\s+REG_SZ\s+(.+)`)
	for _, k := range keys {
		b, err := quietCmd("reg", "query", k, "/v", "InstallPath").Output()
		if err != nil {
			continue
		}
		if m := re.FindStringSubmatch(string(b)); m != nil {
			p := strings.TrimSpace(m[1])
			out = append(out, p, filepath.Dir(filepath.Clean(p)))
		}
	}
	return out
}

func findAddOns() (string, bool) {
	cands := registryWoW()
	for d := 'C'; d <= 'Z'; d++ {
		root := string(d) + `:\`
		if !exists(root) {
			continue
		}
		for _, sub := range []string{
			`Program Files (x86)\World of Warcraft`, `Program Files\World of Warcraft`,
			`World of Warcraft`, `Games\World of Warcraft`, `Blizzard\World of Warcraft`,
			`Program Files (x86)\Blizzard\World of Warcraft`, `Battle.net\World of Warcraft`,
		} {
			cands = append(cands, filepath.Join(root, sub))
		}
	}
	for _, c := range cands {
		if a, ok := normalize(c); ok {
			return a, true
		}
	}
	return "", false
}

func installedVersion(addons string) string {
	b, err := os.ReadFile(filepath.Join(addons, addonName, addonName+".toc"))
	if err != nil {
		return ""
	}
	m := regexp.MustCompile(`(?m)^##\s*Version:\s*(\S+)`).FindStringSubmatch(string(b))
	if m == nil {
		return "unknown"
	}
	return m[1]
}

func parseVer(v string) []int {
	v = strings.TrimPrefix(strings.TrimSpace(v), "v")
	var out []int
	for _, p := range strings.Split(v, ".") {
		n, _ := strconv.Atoi(regexp.MustCompile(`^\d+`).FindString(p))
		out = append(out, n)
	}
	return out
}

func newer(a, b string) bool { // is a newer than b?
	x, y := parseVer(a), parseVer(b)
	for i := 0; i < len(x) || i < len(y); i++ {
		var p, q int
		if i < len(x) {
			p = x[i]
		}
		if i < len(y) {
			q = y[i]
		}
		if p != q {
			return p > q
		}
	}
	return false
}

type release struct {
	Tag    string `json:"tag_name"`
	Name   string `json:"name"`
	Body   string `json:"body"`
	Assets []struct {
		Name string `json:"name"`
		URL  string `json:"browser_download_url"`
		Size int64  `json:"size"`
	} `json:"assets"`
}

var client = &http.Client{Timeout: 60 * time.Second}

func latest() (*release, string, int64, error) {
	// the API answers the newest release; the zip asset is the add-on
	api := os.Getenv("COWCRAFT_API") // for testing only
	if api == "" {
		api = "https://api.github.com"
	}
	req, _ := http.NewRequest("GET", api+"/repos/"+repo+"/releases/latest", nil)
	req.Header.Set("Accept", "application/vnd.github+json")
	req.Header.Set("User-Agent", "CowCraftUpdater/"+version)
	resp, err := client.Do(req)
	if err != nil {
		return nil, "", 0, err
	}
	defer resp.Body.Close()
	if resp.StatusCode == 404 {
		return nil, "", 0, errors.New("no release published yet")
	}
	if resp.StatusCode != 200 {
		return nil, "", 0, fmt.Errorf("GitHub answered %s", resp.Status)
	}
	var r release
	if err := json.NewDecoder(resp.Body).Decode(&r); err != nil {
		return nil, "", 0, err
	}
	for _, a := range r.Assets {
		if strings.HasPrefix(a.Name, addonName+"-") && strings.HasSuffix(strings.ToLower(a.Name), ".zip") {
			return &r, a.URL, a.Size, nil
		}
	}
	return nil, "", 0, errors.New("the latest release has no CowCraft zip")
}

type progress struct {
	total, done int64
	last        time.Time
	cb          func(done, total int64)
}

func (p *progress) Write(b []byte) (int, error) {
	p.done += int64(len(b))
	if p.cb != nil && (time.Since(p.last) > 100*time.Millisecond || p.done == p.total) {
		p.last = time.Now()
		p.cb(p.done, p.total)
	}
	return len(b), nil
}

func download(url string, size int64, cb func(done, total int64)) (string, error) {
	req, _ := http.NewRequest("GET", url, nil)
	req.Header.Set("User-Agent", "CowCraftUpdater/"+version)
	resp, err := (&http.Client{Timeout: 10 * time.Minute}).Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()
	if resp.StatusCode != 200 {
		return "", fmt.Errorf("download failed: %s", resp.Status)
	}
	f, err := os.CreateTemp("", "CowCraft-*.zip")
	if err != nil {
		return "", err
	}
	defer f.Close()
	if resp.ContentLength > 0 {
		size = resp.ContentLength
	}
	_, err = io.Copy(f, io.TeeReader(resp.Body, &progress{total: size, cb: cb}))
	return f.Name(), err
}

// unzip into AddOns\CowCraft.new, check it, then swap it in for the old folder
func install(zipPath, addons string) (int, error) {
	zr, err := zip.OpenReader(zipPath)
	if err != nil {
		return 0, fmt.Errorf("the download isn't a valid zip: %w", err)
	}
	defer zr.Close()
	staging := filepath.Join(addons, addonName+".new")
	_ = os.RemoveAll(staging)
	prefix := addonName + "/"
	n := 0
	for _, f := range zr.File {
		name := strings.ReplaceAll(f.Name, `\`, "/")
		if !strings.HasPrefix(name, prefix) {
			continue // only the CowCraft folder, nothing else
		}
		rel := strings.TrimPrefix(name, prefix)
		if rel == "" || strings.Contains(rel, "..") {
			continue
		}
		dst := filepath.Join(staging, filepath.FromSlash(rel))
		if f.FileInfo().IsDir() {
			_ = os.MkdirAll(dst, 0o755)
			continue
		}
		if err := os.MkdirAll(filepath.Dir(dst), 0o755); err != nil {
			return 0, err
		}
		rc, err := f.Open()
		if err != nil {
			return 0, err
		}
		out, err := os.Create(dst)
		if err != nil {
			rc.Close()
			return 0, err
		}
		_, err = io.Copy(out, rc)
		rc.Close()
		out.Close()
		if err != nil {
			return 0, err
		}
		n++
	}
	if !exists(filepath.Join(staging, addonName+".toc")) {
		_ = os.RemoveAll(staging)
		return 0, errors.New("the download doesn't contain CowCraft.toc, nothing was changed")
	}
	target := filepath.Join(addons, addonName)
	old := filepath.Join(addons, addonName+".old")
	_ = os.RemoveAll(old)
	if exists(target) {
		if err := os.Rename(target, old); err != nil {
			_ = os.RemoveAll(staging)
			return 0, fmt.Errorf("couldn't replace the old CowCraft folder (is a file open?): %w", err)
		}
	}
	if err := os.Rename(staging, target); err != nil {
		_ = os.Rename(old, target) // put the old one back
		return 0, err
	}
	_ = os.RemoveAll(old)
	return n, nil
}

func wowRunning() bool {
	b, err := quietCmd("tasklist", "/FI", "IMAGENAME eq Wow.exe", "/NH").Output()
	if err != nil {
		return false
	}
	return strings.Contains(strings.ToLower(string(b)), "wow.exe")
}


// result of one check-and-maybe-install run
type checkResult struct {
	Installed string // version installed before
	Latest    string
	Notes     string
	Updated   bool // we installed something
	Files     int
	Rel       *release
}

// check GitHub and, when install is true and ours is missing or older, install the latest.
func checkAndUpdate(addons string, install_ bool, cb func(done, total int64)) (checkResult, error) {
	var res checkResult
	res.Installed = installedVersion(addons)
	r, url, size, err := latest()
	if err != nil {
		return res, err
	}
	res.Rel = r
	res.Latest = strings.TrimPrefix(r.Tag, "v")
	res.Notes = strings.TrimSpace(strings.ReplaceAll(r.Body, "\r", ""))
	if !install_ || !needsUpdate(res.Installed, res.Latest) {
		return res, nil
	}
	zipPath, err := download(url, size, cb)
	if zipPath != "" {
		defer os.Remove(zipPath)
	}
	if err != nil {
		return res, err
	}
	n, err := install(zipPath, addons)
	if err != nil {
		return res, err
	}
	res.Updated, res.Files = true, n
	return res, nil
}

func needsUpdate(have, latest string) bool {
	return have == "" || have == "unknown" || newer(latest, have)
}

// where the saved folder is, or a fresh search
func resolveAddOns(cfg *config) (string, bool) {
	if cfg.AddOnsDir != "" && exists(cfg.AddOnsDir) {
		return cfg.AddOnsDir, true
	}
	if a, ok := findAddOns(); ok {
		cfg.AddOnsDir = a
		saveConfig(*cfg)
		return a, true
	}
	return "", false
}

const updaterAsset = "CowCraftUpdater.exe"

// cleanupSelf removes the copy left behind by a self-update
func cleanupSelf() {
	if exe, err := os.Executable(); err == nil {
		_ = os.Remove(exe + ".old")
		_ = os.Remove(exe + ".new")
	}
}

// selfUpdate replaces this program with the updater from release r when r is newer.
// Windows lets a running .exe be renamed, so: download to .new, rename us to .old,
// rename .new to our name. The caller then restarts. Returns true when replaced.
func selfUpdate(r *release) (bool, error) {
	if r == nil || version == "dev" || !newer(strings.TrimPrefix(r.Tag, "v"), version) {
		return false, nil
	}
	url := ""
	var size int64
	for _, a := range r.Assets {
		if strings.EqualFold(a.Name, updaterAsset) {
			url, size = a.URL, a.Size
		}
	}
	if url == "" {
		return false, nil
	}
	exe, err := os.Executable()
	if err != nil {
		return false, err
	}
	if p, err := filepath.EvalSymlinks(exe); err == nil {
		exe = p
	}
	tmp, err := download(url, size, nil)
	if tmp != "" {
		defer os.Remove(tmp)
	}
	if err != nil {
		return false, err
	}
	if st, err := os.Stat(tmp); err != nil || st.Size() < 1<<20 {
		return false, errors.New("the new updater download looks broken")
	}
	b, err := os.ReadFile(tmp)
	if err != nil {
		return false, err
	}
	if err := os.WriteFile(exe+".new", b, 0o755); err != nil {
		return false, err
	}
	_ = os.Remove(exe + ".old")
	if err := os.Rename(exe, exe+".old"); err != nil {
		_ = os.Remove(exe + ".new")
		return false, err
	}
	if err := os.Rename(exe+".new", exe); err != nil {
		_ = os.Rename(exe+".old", exe)
		return false, err
	}
	return true, nil
}
