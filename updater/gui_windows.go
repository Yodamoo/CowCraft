//go:build windows

// The Windows app: a small window (no console) plus an optional system-tray mode that
// checks for CowCraft updates every few hours.
package main

import (
	"bytes"
	_ "embed"
	"fmt"
	"image/png"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/lxn/walk"
	. "github.com/lxn/walk/declarative"
	"github.com/lxn/win"
	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/registry"
)

//go:embed res/logo64.png
var logoPNG []byte

const (
	title      = "CowCraft Updater"
	runKey     = `Software\Microsoft\Windows\CurrentVersion\Run`
	runValue   = "CowCraftUpdater"
	repoURL    = "https://github.com/Yodamoo/CowCraft"
	defaultHrs = 6
)

type app struct {
	mw       *walk.MainWindow
	ni       *walk.NotifyIcon
	icon     *walk.Icon
	lblHave  *walk.Label
	lblNew   *walk.Label
	status   *walk.Label
	btn      *walk.PushButton
	bar      *walk.ProgressBar
	notes    *walk.TextEdit
	dir      *walk.LineEdit
	cbTray   *walk.CheckBox
	cbAuto   *walk.CheckBox
	cbStart  *walk.CheckBox
	cfg      config
	addons   string
	latest   string
	busy     sync.Mutex
	quitting bool
	loading  bool
}

func main() {
	tray := false
	for _, a := range os.Args[1:] {
		if a == "--tray" || a == "/tray" {
			tray = true
		}
	}
	if !singleInstance() {
		return
	}
	cleanupSelf()
	a := &app{cfg: loadConfig()}
	if a.cfg.CheckHours <= 0 {
		a.cfg.CheckHours = defaultHrs
	}
	if err := a.build(tray && a.cfg.KeepInTray); err != nil {
		walk.MsgBox(nil, title, "Couldn't open the window: "+err.Error(), walk.MsgBoxIconError)
		return
	}
	a.mw.Run()
	if a.ni != nil {
		a.ni.Dispose()
	}
}

// only one copy at a time; a second start brings the first one's window up
// (after a self-update the new copy waits up to 15 s for the old one to exit)
func singleInstance() bool {
	name, _ := windows.UTF16PtrFromString("Local\\CowCraftUpdaterSingleton")
	wait := os.Getenv("COWCRAFT_WAIT") == "1"
	_ = os.Unsetenv("COWCRAFT_WAIT")
	h, err := windows.CreateMutex(nil, false, name)
	for i := 0; wait && err == windows.ERROR_ALREADY_EXISTS && i < 30; i++ {
		_ = windows.CloseHandle(h)
		time.Sleep(500 * time.Millisecond)
		h, err = windows.CreateMutex(nil, false, name)
	}
	if err == windows.ERROR_ALREADY_EXISTS {
		t, _ := windows.UTF16PtrFromString(title)
		if h := win.FindWindow(nil, t); h != 0 {
			win.ShowWindow(h, win.SW_SHOW)
			win.ShowWindow(h, win.SW_RESTORE)
			win.SetForegroundWindow(h)
		}
		return false
	}
	return true
}

func (a *app) build(hidden bool) error {
	var logo walk.Image
	if img, err := png.Decode(bytes.NewReader(logoPNG)); err == nil {
		if bmp, err := walk.NewBitmapFromImageForDPI(img, 96); err == nil {
			logo = bmp
		}
	}
	if ic, err := walk.NewIconFromResourceId(2); err == nil {
		a.icon = ic
	}
	gray := walk.RGB(110, 110, 110)
	err := MainWindow{
		AssignTo: &a.mw,
		Title:    title,
		Icon:     a.icon,
		Size:     Size{Width: 540, Height: 640},
		MinSize:  Size{Width: 460, Height: 560},
		Visible:  false,
		Layout:   VBox{Margins: Margins{Left: 14, Top: 12, Right: 14, Bottom: 12}, Spacing: 8},
		Children: []Widget{
			Composite{
				Layout: HBox{MarginsZero: true, Spacing: 12},
				Children: []Widget{
					ImageView{Image: logo, MinSize: Size{Width: 64, Height: 64}, MaxSize: Size{Width: 64, Height: 64}},
					Composite{
						Layout: VBox{MarginsZero: true, Spacing: 2},
						Children: []Widget{
							Label{Text: "CowCraft", Font: Font{Family: "Segoe UI", PointSize: 18, Bold: true}},
							Label{Text: "Profession helper for WoW: Forever", TextColor: gray},
						},
					},
					HSpacer{},
				},
			},
			GroupBox{
				Title:  "Version",
				Layout: Grid{Columns: 2, Spacing: 6},
				Children: []Widget{
					Label{Text: "Installed:"}, Label{AssignTo: &a.lblHave, Text: "…", Font: Font{Family: "Segoe UI", PointSize: 9, Bold: true}},
					Label{Text: "Newest:"}, Label{AssignTo: &a.lblNew, Text: "checking…", Font: Font{Family: "Segoe UI", PointSize: 9, Bold: true}},
				},
			},
			Label{AssignTo: &a.status, Text: "Checking for updates…"},
			Composite{
				Layout: HBox{MarginsZero: true, Spacing: 10},
				Children: []Widget{
					PushButton{AssignTo: &a.btn, Text: "Check for updates", MinSize: Size{Width: 150}, OnClicked: a.onButton},
					ProgressBar{AssignTo: &a.bar, MinValue: 0, MaxValue: 100},
				},
			},
			GroupBox{
				Title:  "What's new",
				Layout: VBox{},
				Children: []Widget{
					TextEdit{AssignTo: &a.notes, ReadOnly: true, VScroll: true, MinSize: Size{Height: 120}},
				},
			},
			GroupBox{
				Title:  "WoW: Forever AddOns folder",
				Layout: HBox{},
				Children: []Widget{
					LineEdit{AssignTo: &a.dir, ReadOnly: true},
					PushButton{Text: "Change…", OnClicked: a.pickFolder},
				},
			},
			GroupBox{
				Title:  "Run in the background",
				Layout: VBox{Spacing: 4},
				Children: []Widget{
					CheckBox{AssignTo: &a.cbTray, Text: "Keep running in the system tray and check for updates every few hours", OnCheckedChanged: a.onTray},
					CheckBox{AssignTo: &a.cbAuto, Text: "Install updates automatically (otherwise just tell me)", OnCheckedChanged: a.onOptions},
					CheckBox{AssignTo: &a.cbStart, Text: "Start with Windows (in the tray)", OnCheckedChanged: a.onStart},
				},
			},
			Composite{
				Layout: HBox{MarginsZero: true},
				Children: []Widget{
					Label{Text: "Only ever changes the AddOns\\CowCraft folder. Your settings are never touched.", TextColor: gray},
					HSpacer{},
					LinkLabel{Text: `<a href="` + repoURL + `">GitHub page</a>`, OnLinkActivated: func(l *walk.LinkLabelLink) { openURL(l.URL()) }},
				},
			},
		},
	}.Create()
	if err != nil {
		return err
	}

	a.loading = true
	a.cbTray.SetChecked(a.cfg.KeepInTray)
	a.cbAuto.SetChecked(a.cfg.AutoInstall)
	a.cbStart.SetChecked(autostartOn())
	a.cfg.StartWithWin = a.cbStart.Checked()
	a.loading = false
	a.syncOptionStates()

	if err := a.buildTray(); err != nil {
		return err
	}
	a.mw.Closing().Attach(func(canceled *bool, reason walk.CloseReason) {
		if a.cfg.KeepInTray && !a.quitting {
			*canceled = true
			a.mw.Hide()
			if !a.cfg.TrayHintSeen {
				a.cfg.TrayHintSeen = true
				a.save()
				a.ni.ShowInfo("CowCraft Updater is still running", "It checks for updates in the background. Right-click the cow in the tray to quit.")
			}
		}
	})

	a.findFolder()
	if !hidden {
		a.mw.Show()
	}
	go a.check(hidden && a.cfg.AutoInstall, !hidden)
	go a.loop()
	return nil
}

func (a *app) buildTray() error {
	ni, err := walk.NewNotifyIcon(a.mw)
	if err != nil {
		return err
	}
	a.ni = ni
	if a.icon != nil {
		_ = ni.SetIcon(a.icon)
	}
	_ = ni.SetToolTip(title)
	ni.MouseDown().Attach(func(x, y int, b walk.MouseButton) {
		if b == walk.LeftButton {
			a.showWindow()
		}
	})
	ni.MessageClicked().Attach(a.showWindow)
	open := walk.NewAction()
	_ = open.SetText("Open CowCraft Updater")
	open.Triggered().Attach(a.showWindow)
	chk := walk.NewAction()
	_ = chk.SetText("Check for updates now")
	chk.Triggered().Attach(func() { go a.check(a.cfg.AutoInstall, true) })
	quit := walk.NewAction()
	_ = quit.SetText("Quit")
	quit.Triggered().Attach(a.quit)
	for _, act := range []*walk.Action{open, chk, walk.NewSeparatorAction(), quit} {
		_ = ni.ContextMenu().Actions().Add(act)
	}
	return ni.SetVisible(a.cfg.KeepInTray)
}

func (a *app) showWindow() {
	a.mw.Show()
	win.ShowWindow(a.mw.Handle(), win.SW_RESTORE)
	win.SetForegroundWindow(a.mw.Handle())
}

func (a *app) quit() {
	a.quitting = true
	_ = a.mw.Close()
}

func (a *app) save() {
	cfgMu.Lock()
	defer cfgMu.Unlock()
	saveConfig(a.cfg)
}

func (a *app) ui(f func()) { a.mw.Synchronize(f) }

func (a *app) setStatus(s string) { a.ui(func() { _ = a.status.SetText(s) }) }

func (a *app) findFolder() {
	if p, ok := resolveAddOns(&a.cfg); ok {
		a.addons = p
		_ = a.dir.SetText(p)
	} else {
		a.addons = ""
		_ = a.dir.SetText("(not found)")
	}
	a.showInstalled()
}

func (a *app) showInstalled() {
	have := ""
	if a.addons != "" {
		have = installedVersion(a.addons)
	}
	if have == "" {
		have = "not installed"
	}
	_ = a.lblHave.SetText(have)
}

func (a *app) pickFolder() {
	dlg := &walk.FileDialog{Title: "Pick your World of Warcraft folder (the one with _forever_ in it)"}
	ok, err := dlg.ShowBrowseFolder(a.mw)
	if err != nil || !ok {
		return
	}
	p, found := normalize(dlg.FilePath)
	if !found {
		walk.MsgBox(a.mw, title, "That folder has no _forever_ folder inside.\n\nPick the World of Warcraft folder that WoW: Forever is installed in.", walk.MsgBoxIconWarning)
		return
	}
	a.cfg.AddOnsDir = p
	a.save()
	a.findFolder()
	go a.check(false, true)
}

// the big button: install / update when there's something newer, else check again
func (a *app) onButton() {
	if a.addons == "" {
		a.pickFolder()
		return
	}
	have := installedVersion(a.addons)
	go a.check(a.latest != "" && needsUpdate(have, a.latest), true)
}

func (a *app) onTray() {
	if a.loading {
		return
	}
	a.cfg.KeepInTray = a.cbTray.Checked()
	if !a.cfg.KeepInTray && a.cbStart.Checked() {
		a.cbStart.SetChecked(false) // start with Windows only makes sense in tray mode
	}
	_ = a.ni.SetVisible(a.cfg.KeepInTray)
	a.syncOptionStates()
	a.save()
}

func (a *app) onOptions() {
	if a.loading {
		return
	}
	a.cfg.AutoInstall = a.cbAuto.Checked()
	a.save()
}

func (a *app) onStart() {
	if a.loading {
		return
	}
	on := a.cbStart.Checked()
	if err := setAutostart(on); err != nil {
		walk.MsgBox(a.mw, title, "Couldn't change the Windows startup setting: "+err.Error(), walk.MsgBoxIconWarning)
		a.loading = true
		a.cbStart.SetChecked(autostartOn())
		a.loading = false
		return
	}
	a.cfg.StartWithWin = on
	if on && !a.cbTray.Checked() {
		a.cbTray.SetChecked(true) // fires onTray
	}
	a.save()
}

func (a *app) syncOptionStates() {
	a.cbAuto.SetEnabled(a.cbTray.Checked())
}

// background loop: every 15 minutes see whether a check is due
func (a *app) loop() {
	t := time.NewTicker(15 * time.Minute)
	for range t.C {
		if !a.cfg.KeepInTray {
			continue
		}
		if time.Since(a.cfg.LastCheck) >= time.Duration(a.cfg.CheckHours)*time.Hour {
			a.check(a.cfg.AutoInstall, false)
		}
	}
}

// check GitHub; install when asked (or when auto-install is on in the background).
// loud: the user is looking, so report everything in the window.
func (a *app) check(doInstall, loud bool) {
	if !a.busy.TryLock() {
		return
	}
	defer a.busy.Unlock()
	addons := a.addons
	a.ui(func() {
		a.btn.SetEnabled(false)
		_ = a.status.SetText("Checking for updates…")
		a.bar.SetValue(0)
	})
	defer a.ui(func() { a.btn.SetEnabled(true) })
	if addons == "" {
		a.ui(func() {
			_ = a.lblNew.SetText("–")
			_ = a.status.SetText("I couldn't find WoW: Forever. Click Change… and pick your World of Warcraft folder.")
			_ = a.btn.SetText("Pick WoW folder…")
		})
		return
	}
	res, err := checkAndUpdate(addons, doInstall, func(done, total int64) {
		if total > 0 {
			a.ui(func() { a.bar.SetValue(int(done * 100 / total)) })
		}
	})
	a.cfg.LastCheck = time.Now()
	a.save()
	if err != nil {
		a.ui(func() {
			_ = a.status.SetText("Couldn't check: " + err.Error() + ". Nothing was changed.")
			_ = a.btn.SetText("Try again")
		})
		return
	}
	a.latest = res.Latest
	have := installedVersion(addons)
	a.ui(func() {
		_ = a.lblNew.SetText(res.Latest)
		_ = a.notes.SetText(strings.ReplaceAll(res.Notes, "\n", "\r\n"))
		a.showInstalled()
		switch {
		case res.Updated:
			a.bar.SetValue(100)
			msg := "Done: CowCraft " + res.Latest + " is installed. "
			if wowRunning() {
				if res.Installed == "" {
					msg += "Restart WoW to load it, then type /cc."
				} else {
					msg += "Type /reload in game to load it."
				}
			} else {
				msg += "Start WoW and type /cc."
			}
			_ = a.status.SetText(msg)
			_ = a.btn.SetText("Check for updates")
			if !loud || !a.mw.Visible() {
				a.ni.ShowInfo("CowCraft updated to "+res.Latest, "Type /reload in game to load it.")
			}
		case needsUpdate(have, res.Latest):
			verb := "Update"
			if have == "" {
				verb = "Install"
			}
			_ = a.status.SetText(fmt.Sprintf("CowCraft %s is available. Click %s.", res.Latest, verb))
			_ = a.btn.SetText(verb + " " + res.Latest)
			if !loud || !a.mw.Visible() {
				a.ni.ShowInfo("CowCraft "+res.Latest+" is available", "Click here to open the updater and install it.")
			}
		default:
			_ = a.status.SetText("You're up to date.")
			_ = a.btn.SetText("Check for updates")
		}
	})
	// keep the updater itself current too (same release, CowCraftUpdater.exe)
	if ok, err := selfUpdate(res.Rel); err == nil && ok {
		a.ui(func() { a.restart() })
	}
}

// start the freshly downloaded updater and quit this one
func (a *app) restart() {
	exe, err := os.Executable()
	if err != nil {
		return
	}
	args := []string{}
	if !a.mw.Visible() {
		args = append(args, "--tray")
	}
	if a.ni != nil {
		_ = a.ni.SetVisible(false)
	}
	// release the single-instance lock first by letting this process exit right after starting the new one
	cmd := exec.Command(exe, args...)
	cmd.Env = append(os.Environ(), "COWCRAFT_WAIT=1")
	if err := cmd.Start(); err != nil {
		return
	}
	a.quitting = true
	_ = a.mw.Close()
}

// ---- Windows startup (HKCU Run key, no admin needed) ----

// a stable copy of the updater for startup, so it still works if the download is deleted
func stableExe() (string, error) {
	exe, err := os.Executable()
	if err != nil {
		return "", err
	}
	dir := filepath.Join(os.Getenv("LOCALAPPDATA"), "CowCraftUpdater")
	dst := filepath.Join(dir, "CowCraftUpdater.exe")
	if strings.EqualFold(filepath.Clean(exe), filepath.Clean(dst)) {
		return dst, nil
	}
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", err
	}
	in, err := os.Open(exe)
	if err != nil {
		return "", err
	}
	defer in.Close()
	out, err := os.Create(dst)
	if err != nil {
		return exe, nil // in use (already running from there): keep the current path
	}
	defer out.Close()
	if _, err := io.Copy(out, in); err != nil {
		return "", err
	}
	return dst, nil
}

func autostartOn() bool {
	k, err := registry.OpenKey(registry.CURRENT_USER, runKey, registry.QUERY_VALUE)
	if err != nil {
		return false
	}
	defer k.Close()
	_, _, err = k.GetStringValue(runValue)
	return err == nil
}

func setAutostart(on bool) error {
	k, _, err := registry.CreateKey(registry.CURRENT_USER, runKey, registry.SET_VALUE|registry.QUERY_VALUE)
	if err != nil {
		return err
	}
	defer k.Close()
	if !on {
		if err := k.DeleteValue(runValue); err != nil && err != registry.ErrNotExist {
			return err
		}
		return nil
	}
	exe, err := stableExe()
	if err != nil {
		return err
	}
	return k.SetStringValue(runValue, `"`+exe+`" --tray`)
}

func openURL(u string) {
	verb, _ := windows.UTF16PtrFromString("open")
	p, _ := windows.UTF16PtrFromString(u)
	win.ShellExecute(0, verb, p, nil, nil, win.SW_SHOWNORMAL)
}

