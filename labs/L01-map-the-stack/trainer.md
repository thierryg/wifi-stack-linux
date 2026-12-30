# L01 trainer notes

**Timing.** 5 minutes to start the VM and read `start/map.sh`, 10 for the five columns, 5 to compare.

## Usual failures

- `readlink` without `-f` prints a relative path. `basename` still works, but following it by hand does not.
- `wpa_cli` and `hostapd_cli` need root and the default socket directories. A daemon started with another `ctrl_interface` stays silent: *no answer* is not proof of *no daemon*. The cross-check is `ps` plus the daemon's configuration file.
- A missing `hwflags` file also happens when debugfs is not mounted, or without `CONFIG_MAC80211_DEBUGFS`. On a machine with a production kernel, use `lsmod` (does the driver depend on mac80211?).

## Answers

- **Why does the bus column show the driver's name?** `mac80211_hwsim` creates its devices in its own class, without a bus. On real hardware the value is a bus name.
- **Why no firmware?** The driver implements everything in the kernel. `ethtool -i` prints `N/A`.
- **Unnamed interface (going further).** A P2P-Device wdev, created by wpa_supplicant on radios that support it. It has no `net_device`, so there is no entry in `/sys/class/net`.
- **Laptop.** Expect `pci`, a firmware version, and usually `mac80211` for iwlwifi, ath, mt76, and rtw drivers; `firmware` for brcmfmac.

`check.sh` compares the table with sysfs on the same VM. It does not accept `todo`, so `start/` passes only the first criterion (phy and interface are given).
