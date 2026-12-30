#!/bin/sh
# SPDX-License-Identifier: BSD-3-Clause
. "$LAB/setup.sh"
sh "$LAB/solution/map.sh" > "$OUT/map.tsv"
cat "$OUT/map.tsv"
# Evidence for the write-up: the same facts, seen from other tools
run lsmod
run iw dev
run ethtool -i wlan0
runs 'readlink -f /sys/class/ieee80211/phy0/device'
runs 'ps -o pid,args -C hostapd,wpa_supplicant'
