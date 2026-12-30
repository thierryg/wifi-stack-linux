#!/bin/sh
# measure.sh - latency under load with one airtime setting (L10).
#
#   measure.sh SOURCE SETTING AQL_ENABLE FAST_IP SLOW_IP
#
# Run it on the access point, as root, with PHY and IFACE set. SOURCE is
# "measured" on hardware and "simulated" in the VM: it is written in the first
# column of $OUT/latency.tsv, so that the two are never confused.
# AQL_ENABLE is the value written to the debugfs file aql_enable, or "-" to
# measure without load. LOAD_MBIT is the load in Mb/s (default 20). PREFIX is
# put before the commands that send traffic, such as "ip netns exec ap": debugfs
# is not visible inside `ip netns exec`, so the script itself stays outside.
# SPDX-License-Identifier: BSD-3-Clause
set -eu
source=$1 setting=$2 aql=$3 fast=$4 slow=$5
: "${PHY:?}" "${IFACE:?}" "${OUT:?}"
# shellcheck disable=SC2086
traffic() { ${PREFIX:-} "$@"; }
here=$(dirname "$0")
debug=/sys/kernel/debug/ieee80211/$PHY
file=$OUT/latency.tsv
[ -s "$file" ] ||
    printf 'source\tsetting\tp50_ms\tp95_ms\tmax_ms\tloss_pct\taql_pending_us\n' > "$file"

load=""
if [ "$aql" != - ]; then
    echo "$aql" > "$debug/aql_enable"
    traffic python3 "$here/load.py" send "$slow" 5001 "${LOAD_MBIT:-20}" 25 & load=$!
    sleep 3
fi
traffic ping -D -i 0.1 -c 200 -W 3 "$fast" > "$OUT/ping-$setting.txt" & ping=$!
sleep 5
# Snapshots in the middle of the run: airtime pending, and per-station queues
cat "$debug/aql_pending" > "$OUT/aql-pending-$setting.txt"
for d in "$debug/netdev:$IFACE"/stations/*; do
    echo "== ${d##*/}"; cat "$d/aqm" "$d/airtime"; [ ! -e "$d/aql" ] || cat "$d/aql"
done > "$OUT/stations-$setting.txt"
wait "$ping" || true
[ -z "$load" ] || wait "$load"

pending=$(awk '$1 == "total" { print $2 }' "$OUT/aql-pending-$setting.txt")
loss=$(sed -n 's/.*, \([0-9.]*\)% packet loss.*/\1/p' "$OUT/ping-$setting.txt")
sed -n 's/.*time=\([0-9.]*\) ms.*/\1/p' "$OUT/ping-$setting.txt" | sort -n |
    awk -v s="$source" -v n="$setting" -v l="$loss" -v p="$pending" '
        { t[NR] = $1 }
        END { if (!NR) exit 1
              a = int(NR * .5 + .5); b = int(NR * .95 + .5)
              printf "%s\t%s\t%s\t%s\t%s\t%s\t%s\n", s, n, t[a], t[b], t[NR], l, p }' >> "$file"
tail -1 "$file"
