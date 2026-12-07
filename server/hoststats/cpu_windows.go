//go:build windows

package hoststats

import (
	"unsafe"

	"golang.org/x/sys/windows"
)

// x/sys/windows n'enveloppe pas GetSystemTimes : on l'appelle dans kernel32.
var procGetSystemTimes = windows.NewLazySystemDLL("kernel32.dll").NewProc("GetSystemTimes")

// GetSystemTimes : le temps noyau comprend le temps d'inactivité.
func readCPUTimes() (cpuTimes, error) {
	var idle, kernel, user windows.Filetime
	ok, _, err := procGetSystemTimes.Call(
		uintptr(unsafe.Pointer(&idle)),
		uintptr(unsafe.Pointer(&kernel)),
		uintptr(unsafe.Pointer(&user)),
	)
	if ok == 0 {
		return cpuTimes{}, err
	}
	ticks := func(ft windows.Filetime) uint64 {
		return uint64(ft.HighDateTime)<<32 | uint64(ft.LowDateTime)
	}
	return cpuTimes{idle: ticks(idle), total: ticks(kernel) + ticks(user)}, nil
}
