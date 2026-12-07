//go:build !windows

package hoststats

import (
	"fmt"
	"os"
	"syscall"
)

func diskOf(path string) (Disk, error) {
	var st syscall.Statfs_t
	if err := syscall.Statfs(path, &st); err != nil {
		return Disk{}, err
	}
	bsize := uint64(st.Bsize)
	return Disk{
		TotalBytes: uint64(st.Blocks) * bsize,
		FreeBytes:  uint64(st.Bavail) * bsize,
	}, nil
}

// volumeID : le périphérique du dossier. Dans un conteneur, deux montages
// d'un même disque de l'hôte portent le même numéro.
func volumeID(path string) (string, error) {
	info, err := os.Stat(path)
	if err != nil {
		return "", err
	}
	st, ok := info.Sys().(*syscall.Stat_t)
	if !ok {
		return path, nil
	}
	return fmt.Sprint(st.Dev), nil
}
