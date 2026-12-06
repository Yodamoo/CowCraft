//go:build !windows

// Console version for testing the updater logic on Linux/macOS:
//   COWCRAFT_API=http://127.0.0.1:8765 ./updater --dir /path/to/_forever_/Interface/AddOns
package main

import (
	"fmt"
	"os"
)

func main() {
	cfg := loadConfig()
	if len(os.Args) > 2 && os.Args[1] == "--dir" {
		if a, ok := normalize(os.Args[2]); ok {
			cfg.AddOnsDir = a
			saveConfig(cfg)
		} else {
			fmt.Println("no _forever_ AddOns folder at", os.Args[2])
			os.Exit(1)
		}
	}
	addons, ok := resolveAddOns(&cfg)
	if !ok {
		fmt.Println("WoW: Forever not found; pass --dir")
		os.Exit(1)
	}
	fmt.Println("AddOns folder:", addons)
	res, err := checkAndUpdate(addons, true, func(d, t int64) {})
	if err != nil {
		fmt.Println("error:", err)
		os.Exit(1)
	}
	if len(os.Args) > 1 && os.Args[len(os.Args)-1] == "--self" {
		ok, err := selfUpdate(res.Rel)
		fmt.Println("self-update:", ok, err)
	}
	fmt.Println("installed before:", res.Installed, "latest:", res.Latest, "updated:", res.Updated, "files:", res.Files)
}
