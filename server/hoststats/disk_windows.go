//go:build windows

package hoststats

import (
	"os"
	"path/filepath"
	"strings"

	"golang.org/x/sys/windows"
)

func diskOf(path string) (Disk, error) {
	p, err := windows.UTF16PtrFromString(path)
	if err != nil {
		return Disk{}, err
	}
	var free, total, totalFree uint64
	if err := windows.GetDiskFreeSpaceEx(p, &free, &total, &totalFree); err != nil {
		return Disk{}, err
	}
	return Disk{TotalBytes: total, FreeBytes: free}, nil
}

// volumeID : la lettre de lecteur (ou le partage UNC) du dossier.
func volumeID(path string) (string, error) {
	if _, err := os.Stat(path); err != nil {
		return "", err
	}
	abs, err := filepath.Abs(path)
	if err != nil {
		return "", err
	}
	return strings.ToLower(filepath.VolumeName(abs)), nil
}
