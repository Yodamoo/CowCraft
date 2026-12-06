// CowCraft Updater: installs and updates the CowCraft add-on for WoW: Forever.
//
// It finds your World of Warcraft _forever_ AddOns folder (or asks you once and remembers it),
// checks the latest CowCraft release on GitHub, and installs it if yours is missing or older.
// It only ever touches the AddOns\CowCraft folder. Your settings (WTF\...\CowCraft.lua) are not touched.
package main

import (
	"archive/zip"
	"bufio"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"
)

const (
	repo      = "Yodamoo/CowCraft"
	addonName = "CowCraft"
)

var version = "dev" // set at build time: -ldflags "-X main.version=1.0.0"

type config struct {
	AddOnsDir string `json:"addonsDir"`
}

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
		b, err := exec.Command("reg", "query", k, "/v", "InstallPath").Output()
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

// Windows folder picker through PowerShell (no extra files needed)
func pickFolder() string {
	ps := `Add-Type -AssemblyName System.Windows.Forms;` +
		`$f = New-Object System.Windows.Forms.FolderBrowserDialog;` +
		`$f.Description = 'Pick your World of Warcraft folder (the one with _forever_ in it)';` +
		`$f.ShowNewFolderButton = $false;` +
		`if ($f.ShowDialog() -eq 'OK') { $f.SelectedPath }`
	b, err := exec.Command("powershell", "-NoProfile", "-STA", "-Command", ps).Output()
	if err != nil {
		return ""
	}
	return strings.TrimSpace(string(b))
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
}

func (p *progress) Write(b []byte) (int, error) {
	p.done += int64(len(b))
	if time.Since(p.last) > 150*time.Millisecond || p.done == p.total {
		p.last = time.Now()
		if p.total > 0 {
			pct := int(p.done * 100 / p.total)
			bar := strings.Repeat("#", pct/4) + strings.Repeat("-", 25-pct/4)
			fmt.Printf("\r  [%s] %3d%%  %d KB", bar, pct, p.done/1024)
		} else {
			fmt.Printf("\r  %d KB", p.done/1024)
		}
	}
	return len(b), nil
}

func download(url string, size int64) (string, error) {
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
	_, err = io.Copy(f, io.TeeReader(resp.Body, &progress{total: size}))
	fmt.Println()
	return f.Name(), err
}

// unzip into AddOns\CowCraft.new, check it, then swap it in for the old folder
func install(zipPath, addons string) error {
	zr, err := zip.OpenReader(zipPath)
	if err != nil {
		return fmt.Errorf("the download isn't a valid zip: %w", err)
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
			return err
		}
		rc, err := f.Open()
		if err != nil {
			return err
		}
		out, err := os.Create(dst)
		if err != nil {
			rc.Close()
			return err
		}
		_, err = io.Copy(out, rc)
		rc.Close()
		out.Close()
		if err != nil {
			return err
		}
		n++
	}
	if !exists(filepath.Join(staging, addonName+".toc")) {
		_ = os.RemoveAll(staging)
		return errors.New("the download doesn't contain CowCraft.toc, nothing was changed")
	}
	target := filepath.Join(addons, addonName)
	old := filepath.Join(addons, addonName+".old")
	_ = os.RemoveAll(old)
	if exists(target) {
		if err := os.Rename(target, old); err != nil {
			_ = os.RemoveAll(staging)
			return fmt.Errorf("couldn't replace the old CowCraft folder (is a file open?): %w", err)
		}
	}
	if err := os.Rename(staging, target); err != nil {
		_ = os.Rename(old, target) // put the old one back
		return err
	}
	_ = os.RemoveAll(old)
	fmt.Printf("  Installed %d files.\n", n)
	return nil
}

func wowRunning() bool {
	b, err := exec.Command("tasklist", "/FI", "IMAGENAME eq Wow.exe", "/NH").Output()
	if err != nil {
		return false
	}
	return strings.Contains(strings.ToLower(string(b)), "wow.exe")
}

func pause() {
	fmt.Print("\nPress Enter to close.")
	bufio.NewReader(os.Stdin).ReadString('\n')
}

func run() error {
	fmt.Printf("CowCraft Updater %s\n", version)
	fmt.Println(strings.Repeat("=", 40))

	cfg := loadConfig()
	change := len(os.Args) > 1 && (os.Args[1] == "--pick" || os.Args[1] == "/pick")
	addons := cfg.AddOnsDir
	if change || addons == "" || !exists(addons) {
		addons = ""
		if !change {
			if a, ok := findAddOns(); ok {
				addons = a
			}
		}
		for addons == "" {
			fmt.Println("I couldn't find WoW: Forever. Pick your World of Warcraft folder in the window that opens...")
			p := pickFolder()
			if p == "" {
				return errors.New("no folder picked")
			}
			if a, ok := normalize(p); ok {
				addons = a
			} else {
				fmt.Println("  That folder has no _forever_ inside. Try again (pick the World of Warcraft folder).")
			}
		}
		cfg.AddOnsDir = addons
		saveConfig(cfg)
	}
	fmt.Println("AddOns folder:", addons)

	have := installedVersion(addons)
	if have == "" {
		fmt.Println("CowCraft is not installed yet.")
	} else {
		fmt.Println("Installed version:", have)
	}

	fmt.Println("Checking for the latest version...")
	r, url, size, err := latest()
	if err != nil {
		return err
	}
	tag := strings.TrimPrefix(r.Tag, "v")
	fmt.Println("Latest version:   ", tag)
	if have != "" && have != "unknown" && !newer(tag, have) {
		fmt.Println("\nYou're up to date. Nothing to do.")
		return nil
	}

	fmt.Println("\nDownloading", tag, "...")
	zipPath, err := download(url, size)
	if zipPath != "" {
		defer os.Remove(zipPath)
	}
	if err != nil {
		return err
	}
	fmt.Println("Installing...")
	if err := install(zipPath, addons); err != nil {
		return err
	}
	fmt.Printf("\nDone: CowCraft %s is installed.\n", tag)
	if strings.TrimSpace(r.Body) != "" {
		fmt.Println("\nWhat's new:")
		for _, l := range strings.Split(strings.TrimSpace(r.Body), "\n") {
			fmt.Println("  " + strings.TrimRight(l, "\r"))
		}
	}
	if wowRunning() {
		fmt.Println("\nWoW is running: type /reload in game (or restart WoW if this was a first install).")
	} else {
		fmt.Println("\nStart WoW and type /cc in game.")
	}
	return nil
}

func main() {
	if err := run(); err != nil {
		fmt.Println("\nSomething went wrong:", err)
		fmt.Println("Nothing in your AddOns folder was changed unless it says Installed above.")
		fmt.Println("Run CowCraftUpdater.exe --pick to choose a different WoW folder.")
	}
	pause()
}
