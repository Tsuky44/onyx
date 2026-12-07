//go:build !linux && !windows

package hoststats

import "errors"

// errCPUUnsupported : la plateforme n'expose pas ses compteurs (macOS…).
var errCPUUnsupported = errors.New("hoststats: cpu usage not available on this platform")

func readCPUTimes() (cpuTimes, error) { return cpuTimes{}, errCPUUnsupported }
