// wifi-scan: list Wi-Fi interfaces and their current link and station info
// through nl80211, in Go, with the mdlayher/wifi netlink library.
//
// For each wireless interface it prints the type, the associated BSS (SSID,
// BSSID, frequency) and the station statistics (signal, tx/rx bitrate). This
// is the read-only nl80211 state the kernel exposes -- the Go equivalent of
// `iw dev` + `iw dev wlan0 link` + `station dump`.
//
// Run: go run ./cmd/wifi-scan
package main

import (
	"fmt"
	"os"

	"github.com/mdlayher/wifi"
)

func main() {
	c, err := wifi.New()
	if err != nil {
		fmt.Fprintln(os.Stderr, "nl80211:", err)
		os.Exit(1)
	}
	defer c.Close()

	ifis, err := c.Interfaces()
	if err != nil {
		fmt.Fprintln(os.Stderr, "interfaces:", err)
		os.Exit(1)
	}
	if len(ifis) == 0 {
		fmt.Println("no Wi-Fi interfaces found")
		return
	}

	for _, ifi := range ifis {
		if ifi.Name == "" {
			continue
		}
		fmt.Printf("%s  type=%v  mac=%s  freq=%d MHz\n",
			ifi.Name, ifi.Type, ifi.HardwareAddr, ifi.Frequency)

		if bss, err := c.BSS(ifi); err == nil {
			fmt.Printf("  BSS: ssid=%q bssid=%s freq=%d status=%v\n",
				bss.SSID, bss.BSSID, bss.Frequency, bss.Status)
		}
		if stations, err := c.StationInfo(ifi); err == nil {
			for _, s := range stations {
				fmt.Printf("  station %s  signal=%d dBm  tx=%.1f Mbit/s rx=%.1f Mbit/s\n",
					s.HardwareAddr, s.Signal,
					float64(s.TransmitBitrate)/1e6, float64(s.ReceiveBitrate)/1e6)
			}
		}
	}
}
