#!/bin/sh
# L10 solution, simulated fallback: ping the near station while the far one is
# loaded, without and with Airtime Queue Limits.
# SPDX-License-Identifier: BSD-3-Clause
set -eu
HWSIM_ARGS="radios=3"
. labs/common/env.sh
# shellcheck source=labs/L10-queues-airtime/sim/testbed.sh
. "$LAB/sim/testbed.sh"

echo "## Idle, then the same load with two settings"
measure idle -
measure aql-off 0
measure aql-on 1

echo "## Results (SIMULATED)"
run cat "$OUT/latency.tsv"
run cat "$OUT/aql-pending-aql-off.txt"
run cat "$OUT/aql-pending-aql-on.txt"
run cat "$OUT/stations-aql-on.txt"
runs "ip netns exec ap iw dev wlan0 station dump | grep -E 'Station|tx bitrate|tx retries|tx failed'"
awk -F '\t' '$2 == "aql-off" { a = $4 } $2 == "aql-on" { b = $4 }
    END { printf "simulated: 95th percentile under load, %.0f ms without AQL and %.0f ms with it (ratio %.1f). The backlog moves from the driver queue to the mac80211 queue of the far station.\n", a, b, a / b }' \
    "$OUT/latency.tsv" > "$OUT/conclusion.txt"
run cat "$OUT/conclusion.txt"
