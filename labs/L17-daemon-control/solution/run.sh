#!/bin/sh
# L17 solution: watch the control socket while the station roams, then loses
# its access point.
# SPDX-License-Identifier: BSD-3-Clause
set -eu
. labs/common/env.sh
# shellcheck source=labs/L17-daemon-control/testbed.sh
. "$LAB/testbed.sh"
script=$LAB/${L17_SCRIPT:-solution/wifi-watch.py}

l17_testbed
lab_wait 20 sh -c "wpa_cli -i wlan2 status | grep -q wpa_state=COMPLETED"
# Start from a known access point: wlan0, channel 1
wpa_cli -i wlan2 roam "$bssid0" >/dev/null
lab_wait 10 sh -c "wpa_cli -i wlan2 status | grep -q ^bssid=$bssid0"
sleep 1

echo "## 1. Start the script"
python3 "$script" wlan2 --gateway 10.17.0.1 --log "$OUT/events.jsonl" 2> "$OUT/watch.err" &
watcher=$!
lab_wait 10 grep -q '"start"' "$OUT/events.jsonl"

echo "## 2. The access point steers the station to channel 6"
l17_steer 0 "$bssid1" 6
lab_wait 20 sh -c "wpa_cli -i wlan2 status | grep -q ^bssid=$bssid1" || true
sleep 3

echo "## 3. That access point disappears without a deauthentication frame"
ip netns exec net ip link set wlan1 down
lab_wait 30 sh -c "wpa_cli -i wlan2 status | grep -q ^bssid=$bssid0" || true
sleep 4

kill "$watcher" 2>/dev/null || true
wait "$watcher" || true
printf 'ap0=%s\nap1=%s\n' "$bssid0" "$bssid1" > "$OUT/bssids.txt"
run cat "$OUT/bssids.txt"
run cat "$OUT/events.jsonl"
runs "grep -E 'CTRL-EVENT-(CONN|DISCONN|SCAN-S)|WNM|Associated' $OUT/wpas.log"
run cat "$OUT/watch.err"
