# M. Bring-up checklist

Follow the order. Each step has a proof; do not go on without it. Module 23 explains, and Lab L22 provides a parser for the boot log.

| Step | Do | Proof |
|---|---|---|
| 1. Power | Measure each rail and its order on the scope | Levels and delays match the module's data sheet |
| 2. Clock | Check the reference and 32.768 kHz clocks | Frequency and level at the module pin |
| 3. Reset, enable | Check polarity and delay after power | The edge comes after stable rails |
| 4. Enumeration | SDIO: `dmesg`; PCIe: `lspci -nn`; USB: `lsusb` | Expected vendor and device ID |
| 5. Driver | Module loaded or built in, device bound | `/sys/class/ieee80211/phy0` exists |
| 6. Firmware | Firmware, board data, and NVRAM found | No `Direct firmware load ... failed` in the log |
| 7. Interface | `ip link set wlan0 up` | No error; the device draws the expected current |
| 8. Regulatory | Country set from the product's configuration | `iw reg get` shows the expected rules |
| 9. Scan | `iw dev wlan0 scan` | A known AP is present, with plausible signal on every antenna |
| 10. Association | WPA3 to a reference AP | `iw dev wlan0 link`, then a DHCP address |
| 11. Throughput | iperf3 in both directions, conducted | At least 60% of the PHY rate for a clean link |
| 12. Stability | 24 hours of traffic, 1000 reconnections | No firmware restart, no memory growth |
| 13. Power | Current when idle, associated, suspended | Within the energy budget |
| 14. Suspend | 100 suspend and resume cycles, with wake-up | Reconnects each time |
| 15. Coexistence | Bluetooth audio during a transfer | No audible gap; throughput noted |
| 16. Temperature | Repeat 11 at both temperature limits | No link loss |
| 17. Factory | Calibration and MAC address written and read back | Values survive an update |
| 18. Compliance | RF tests with the shipping firmware and power tables | Reports for each market |

## When a step fails

- **4 fails:** power, clock, or reset. Software is rarely the cause. Go back to the scope.
- **6 fails:** compare the file name in the log with the image content, then check whether a built-in driver probes before the root file system is mounted.
- **9 finds nothing:** antenna connector, wrong board data, or regulatory rules that forbid the band. Try 2.4 GHz first.
- **10 fails on one band only:** calibration or front-end switch.
- **11 is far too low:** check the bus clock and width before the radio (Module 22).
