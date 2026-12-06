package main

// Minimal Windows shortcut (.lnk) writer, per Microsoft's [MS-SHLLINK] format, so the
// "Start with Windows" option can use a plain shortcut in the user's Startup folder
// (visible and easy to delete) without COM or helper scripts.

import (
	"bytes"
	"encoding/binary"
	"path/filepath"
	"unicode/utf16"
)

func utf16z(s string) []byte {
	u := utf16.Encode([]rune(s))
	b := make([]byte, 0, len(u)*2+2)
	for _, c := range u {
		b = append(b, byte(c), byte(c>>8))
	}
	return append(b, 0, 0)
}

// counted UTF-16 string (no terminator), as StringData wants it
func countedString(s string) []byte {
	u := utf16.Encode([]rune(s))
	b := make([]byte, 2, 2+len(u)*2)
	binary.LittleEndian.PutUint16(b, uint16(len(u)))
	for _, c := range u {
		b = append(b, byte(c), byte(c>>8))
	}
	return b
}

func ansiz(s string) []byte {
	b := make([]byte, 0, len(s)+1)
	for _, r := range s {
		if r < 128 {
			b = append(b, byte(r))
		} else {
			b = append(b, '?')
		}
	}
	return append(b, 0)
}

// makeShortcut returns the bytes of a .lnk pointing at target with the given arguments.
func makeShortcut(target, args, desc string) []byte {
	const (
		hasLinkInfo     = 0x02
		hasName         = 0x04
		hasWorkingDir   = 0x10
		hasArguments    = 0x20
		hasIconLocation = 0x40
		isUnicode       = 0x80
	)
	var buf bytes.Buffer
	le := func(v interface{}) { _ = binary.Write(&buf, binary.LittleEndian, v) }

	// ShellLinkHeader (76 bytes)
	le(uint32(0x4C))
	buf.Write([]byte{0x01, 0x14, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x46})
	flags := uint32(hasLinkInfo | hasWorkingDir | hasIconLocation | isUnicode)
	if args != "" {
		flags |= hasArguments
	}
	if desc != "" {
		flags |= hasName
	}
	le(flags)
	le(uint32(0x20))     // FileAttributes: archive
	buf.Write(make([]byte, 24)) // creation / access / write times
	le(uint32(0))        // FileSize
	le(int32(0))         // IconIndex
	le(uint32(7))        // ShowCommand: SW_SHOWMINNOACTIVE (it starts in the tray anyway)
	le(uint16(0))        // HotKey
	le(uint16(0))        // Reserved1
	le(uint32(0))        // Reserved2
	le(uint32(0))        // Reserved3

	// LinkInfo with VolumeID + LocalBasePath (ANSI and Unicode)
	volume := []byte{}
	{
		var v bytes.Buffer
		_ = binary.Write(&v, binary.LittleEndian, uint32(0x11)) // VolumeIDSize
		_ = binary.Write(&v, binary.LittleEndian, uint32(3))    // DRIVE_FIXED
		_ = binary.Write(&v, binary.LittleEndian, uint32(0))    // serial
		_ = binary.Write(&v, binary.LittleEndian, uint32(0x10)) // VolumeLabelOffset
		v.WriteByte(0)                                          // empty label
		volume = v.Bytes()
	}
	baseA := ansiz(target)
	suffixA := []byte{0}
	baseW := utf16z(target)
	suffixW := []byte{0, 0}
	const hdr = 0x24
	volOff := uint32(hdr)
	baseOff := volOff + uint32(len(volume))
	sufOff := baseOff + uint32(len(baseA))
	baseWOff := sufOff + uint32(len(suffixA))
	sufWOff := baseWOff + uint32(len(baseW))
	total := sufWOff + uint32(len(suffixW))
	le(total)
	le(uint32(hdr))
	le(uint32(1)) // VolumeIDAndLocalBasePath
	le(volOff)
	le(baseOff)
	le(uint32(0)) // CommonNetworkRelativeLinkOffset
	le(sufOff)
	le(baseWOff)
	le(sufWOff)
	buf.Write(volume)
	buf.Write(baseA)
	buf.Write(suffixA)
	buf.Write(baseW)
	buf.Write(suffixW)

	// StringData, in the order the format requires
	if desc != "" {
		buf.Write(countedString(desc))
	}
	buf.Write(countedString(filepath.Dir(target)))
	if args != "" {
		buf.Write(countedString(args))
	}
	buf.Write(countedString(target))

	le(uint32(0)) // TerminalBlock
	return buf.Bytes()
}
