# C. iw and daemon cheat sheet

`phy0`, `wlan0`, and addresses are examples. Commands marked *root* need `CAP_NET_ADMIN`.

## State

| Task | Command |
|---|---|
| Devices and interfaces | `iw dev` |
| Capabilities of a device | `iw phy phy0 info` |
| Current connection | `iw dev wlan0 link` |
| Per-station counters | `iw dev wlan0 station dump` |
| Channel occupancy | `iw dev wlan0 survey dump` |
| Regulatory state | `iw reg get` |
| Radio blocked? | `rfkill list` |
| Driver and firmware | `ethtool -i wlan0` |

## Scan and connect

| Task | Command |
|---|---|
| Scan (*root*) | `iw dev wlan0 scan` |
| Scan one channel, one SSID | `iw dev wlan0 scan freq 5180 ssid lab` |
| Cached results, no scan | `iw dev wlan0 scan dump` |
| Watch events with timestamps | `iw event -t` |
| Supplicant state | `wpa_cli -i wlan0 status` |
| Supplicant log level | `wpa_cli -i wlan0 log_level DEBUG` |
| Force roaming | `wpa_cli -i wlan0 roam 02:00:00:00:01:00` |
| iwd state | `iwctl station wlan0 show` |

## Access point

| Task | Command |
|---|---|
| State and channel | `hostapd_cli -i wlan0 status` |
| Stations | `hostapd_cli -i wlan0 all_sta` |
| Reload keys and BSS settings | `hostapd_cli -i wlan0 reload` |
| Announce a channel switch | `hostapd_cli -i wlan0 chan_switch 5 5240 ht` |
| Disconnect one station | `hostapd_cli -i wlan0 deauthenticate 02:00:00:00:02:00` |

## Interfaces, capture, and lab

| Task | Command |
|---|---|
| Add a monitor interface | `iw phy phy0 interface add mon0 type monitor` |
| Tune a monitor | `iw dev mon0 set freq 5180 80 5210` |
| Move a radio to a namespace | `iw phy phy0 set netns name sta1` |
| Capture netlink | `ip link add nlmon0 type nlmon && ip link set nlmon0 up` |
| Load simulated radios | `modprobe mac80211_hwsim radios=3` |
| See hwsim's medium | `ip link set hwsim0 up` |

## Diagnosis settings, to be undone afterwards

| Task | Command |
|---|---|
| Disable power save | `iw dev wlan0 set power_save off` |
| Set the fragmentation threshold | `iw phy phy0 set frag 512` (undo: `set frag off`) |
| Fix the rate | `iw dev wlan0 set bitrates he-mcs-5 2:7` (undo: `set bitrates`) |
| Kernel messages of mac80211 | `echo 'module mac80211 +p' > /sys/kernel/debug/dynamic_debug/control` |

## Obsolete commands

| Do not use | Use |
|---|---|
| `iwconfig`, `iwlist` | `iw` |
| `iwpriv` | nothing: vendor specific |
| `wpa_supplicant -D wext` | `-D nl80211` |
| `crda` | the kernel loads `regulatory.db` itself |

More options and sample outputs are in the refcards of the [reference handbook](../docs/wifi-stack-linux.md).
