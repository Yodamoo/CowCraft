//go:build windows

package main

import (
	"os/exec"
	"syscall"
)

// run helper programs (reg, tasklist) without flashing a console window
func quietCmd(name string, args ...string) *exec.Cmd {
	c := exec.Command(name, args...)
	c.SysProcAttr = &syscall.SysProcAttr{HideWindow: true, CreationFlags: 0x08000000} // CREATE_NO_WINDOW
	return c
}
