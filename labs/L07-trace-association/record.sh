# record.sh - record one WPA3 association of wlan1 from both sides of nl80211.
# Sourced by start/run.sh and solution/run.sh. Leaves in $OUT:
#   trace.txt    cfg80211 and mac80211 events of phy1 and wlan1, monotonic clock
#   wpas.log     wpa_supplicant -dd -t, wall clock
#   offset       wall clock minus monotonic clock, in seconds
# shellcheck shell=sh
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
wifi_ap wpa3 wlan0 lab-trace 6
_wifi_wpas_conf /tmp/sta.conf wpa3 lab-trace

trace-cmd record -q -C mono -e cfg80211 -e mac80211 -o /tmp/trace.dat > /tmp/trace-cmd.log 2>&1 &
tracer=$!
lab_wait 20 sh -c '[ "$(cat /sys/kernel/tracing/events/mac80211/enable)" = 1 ]'
python3 -c 'import time; print(f"{time.time() - time.clock_gettime(time.CLOCK_MONOTONIC):.6f}")' > "$OUT/offset"
wpa_supplicant -B -dd -t -f "$OUT/wpas.log" -i wlan1 -c /tmp/sta.conf
lab_wait 30 sh -c 'wpa_cli -i wlan1 status | grep -q wpa_state=COMPLETED'
sleep 0.3
kill -INT "$tracer"; wait "$tracer"
trace-cmd report -i /tmp/trace.dat 2>/dev/null | grep -E 'phy1|wlan1|cfg80211_scan_done' > "$OUT/trace.txt"
