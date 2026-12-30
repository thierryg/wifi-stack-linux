#!/bin/sh
# Check $OUT/map.tsv against the machine it was written on.
# SPDX-License-Identifier: BSD-3-Clause
PATH=/opt/venv/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin
. labs/common/check-lib.sh
map=$OUT/map.tsv

# field IFACE COLUMN VALUE
field() { awk -F'\t' -v i="$1" -v c="$2" -v v="$3" '$2 == i && $c == v { ok = 1 } END { exit !ok }' "$map"; }
all() { for i in wlan0 wlan1 wlan2; do field "$i" "$1" "$2" || return 1; done; }
phys() {
    for i in wlan0 wlan1 wlan2; do
        field "$i" 1 "$(cat "/sys/class/net/$i/phy80211/name")" || return 1
    done
}
criterion "each interface is on the right phy" phys
criterion "the driver is $(basename "$(readlink -f /sys/class/net/wlan0/device/driver)")" \
    all 3 "$(basename "$(readlink -f /sys/class/net/wlan0/device/driver)")"
criterion "the bus or class matches sysfs" all 4 "$(basename "$(readlink -f /sys/class/net/wlan0/device/subsystem)")"
criterion "no radio loads firmware" all 5 none
criterion "the MLME runs in mac80211" all 6 mac80211
criterion "hostapd controls wlan0" field wlan0 7 hostapd
criterion "wpa_supplicant controls wlan1" field wlan1 7 wpa_supplicant
criterion "nobody controls wlan2" field wlan2 7 none
verdict
