#!/bin/sh
# Same configuration, bad radio path: do frames need many attempts?
# SPDX-License-Identifier: BSD-3-Clause
: "${IF:=wlan0}" "${GW:=10.42.0.1}" "${STALOG:=/tmp/wifi/l20/sta.log}" "${APLOG:=/tmp/wifi/l20/ap.log}"
count() { iw dev "$IF" station dump | sed -n "s/.*$1:[[:space:]]*\([0-9]*\).*/\1/p" | head -1; }
r0=$(count 'tx retries') p0=$(count 'tx packets')
ping -c 40 -i 0.05 -W 1 "$GW" | tail -2
iw dev "$IF" station dump | grep -E 'tx packets|tx retries|tx failed|signal:'
retries=$(($(count 'tx retries') - ${r0:-0})) packets=$(($(count 'tx packets') - ${p0:-0}))
# More than one retry for two frames, on an idle channel, is not normal
[ "$packets" -gt 0 ] && [ $((retries * 2)) -gt "$packets" ] || exit 1
echo "$retries retries for $packets frames on an idle channel"
