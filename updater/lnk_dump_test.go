package main

import (
	"os"
	"testing"
)

func TestWriteLnk(t *testing.T) {
	if p := os.Getenv("LNK_OUT"); p != "" {
		_ = os.WriteFile(p, makeShortcut(`C:\Users\Bjørn\OneDrive\Desktop\CowCraftUpdater.exe`, "--tray", "CowCraft Updater"), 0o644)
	}
}
