#!/bin/sh
# SPDX-License-Identifier: BSD-3-Clause
. "$LAB/setup.sh"
# What nl80211 says, to compare with what the kernel's memory says
for i in wlan0 wlan1 wlan2; do iw dev "$i" station dump; done > "$OUT/iw-stations.txt"
sh "$LAB/drgn.sh" "$LAB/solution/tree.py" > "$OUT/tree.txt"
cat "$OUT/tree.txt"
