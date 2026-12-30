# L01. Map the stack on a running system

**Goal.** For each radio of a machine, name the driver, the bus, the firmware, the place where the MLME runs, and the daemon in control.

**Duration.** 20 minutes. **Module.** 1.

## Needs

- Docker, the `wifi-course/lab:7.3` image, and `/dev/kvm` if possible
- The object names of Module 1: phy, interface, driver, daemon

## Steps

Work in `start/`, then run your version in the VM as often as you like:

```sh
labs/common/lab-run.sh L01 start        # your version, then the check
labs/common/lab-run.sh L01              # the reference solution
labs/common/lab-run.sh L01 shell        # a shell in the VM, to explore
```

Results land in `build/labs/L01/`: `run.log` is the output of your script, `check.log` the verdict.

`setup.sh` starts three simulated radios: an access point on `wlan0`, a station on `wlan1`, and an idle `wlan2`. `start/map.sh` prints a table with `todo` in five columns.

1. **Driver.** A phy is `/sys/class/ieee80211/phyN`. Its `device` link leads to the parent device. Follow `device/driver`.
2. **Bus.** Follow `device/subsystem`. On real hardware you get `pci`, `usb`, `sdio`, or `platform`.
3. **MLME.** mac80211 creates `/sys/kernel/debug/ieee80211/phyN/hwflags` (*debug only*). A FullMAC driver registers with cfg80211 directly, so the file is missing. Write `mac80211` or `firmware`.
4. **Firmware.** Read `firmware-version` with `ethtool -i`. Write `none` for an empty value or `N/A`.
5. **Daemon.** hostapd and wpa_supplicant each open one control socket per interface. Ask with `hostapd_cli -i IFACE ping` and `wpa_cli -i IFACE ping`.

Keep the column order: phy, interface, driver, bus, firmware, mlme, daemon, separated by tabs.

## Expected result

The table of the reference solution, `build/labs/L01/map.tsv`:

```text
phy	interface	driver	bus	firmware	mlme	daemon
phy0	wlan0	mac80211_hwsim	mac80211_hwsim	none	mac80211	hostapd
phy1	wlan1	mac80211_hwsim	mac80211_hwsim	none	mac80211	wpa_supplicant
phy2	wlan2	mac80211_hwsim	mac80211_hwsim	none	mac80211	none
```

The simulated radio has no bus: its parent device sits in `/sys/devices/virtual/`, and its subsystem is a device class named after the driver. `lsmod` shows the layers as module dependencies:

```text
$ lsmod
Module                  Size  Used by
mac80211_hwsim        356352  0
mac80211             4493312  1 mac80211_hwsim
libarc4                12288  1 mac80211
cfg80211             3383296  2 mac80211_hwsim,mac80211
```

## Cleanup

Nothing to undo: the virtual machine disappears with its radios. Delete `build/labs/L01` if you want.

## Going further

- Run `sudo sh labs/L01-map-the-stack/solution/map.sh` on a laptop. It only reads. Which columns change?
- `iw dev` also lists an *Unnamed/non-netdev interface* on phy1. Who created it, and why does sysfs not show it?
- Find which firmware files a driver can request: `modinfo -F firmware iwlwifi`.
