#!/bin/sh
# scenario.sh - build, load, exercise, and unload toyfmac, inside the lab VM.
#
#   scenario.sh solution|start      results go to $OUT, for check.sh
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
variant=${1:?solution or start}

# env.sh loaded mac80211_hwsim for its helpers; this lab brings its own device
modprobe -r mac80211_hwsim
modprobe cfg80211

"$LAB/build.sh" "$variant" >"$OUT/build.txt" 2>&1 || { cat "$OUT/build.txt"; exit 1; }
ko=/tmp/toy-build/1/toyfmac.ko

connected() { iw dev toy0 link | grep -q '^Connected to'; }

echo "== load"
insmod "$ko"
ip link set toy0 up
iw event -t >"$OUT/events.txt" 2>&1 & events=$!
run iw dev | tee "$OUT/dev.txt"
run ethtool -i toy0 | tee "$OUT/ethtool.txt"

echo "== scan"
run iw dev toy0 scan | tee "$OUT/scan.txt"
run iw dev toy0 scan freq 2412 flush | tee "$OUT/scan-ch1.txt"

echo "== connect to a network that does not exist, then to toy-ap"
run iw dev toy0 connect -w nobody-here | tee "$OUT/connect-bad.txt"
run iw dev toy0 connect -w toy-ap | tee "$OUT/connect.txt"
lab_wait 5 connected
ip addr add 10.15.0.1/24 dev toy0
ip neigh add 10.15.0.2 lladdr 02:00:00:15:00:01 dev toy0
ping -c 3 -i 0.2 -W 1 10.15.0.2 >/dev/null 2>&1    # the fake AP never answers
run iw dev toy0 link | tee "$OUT/link.txt"
run iw dev toy0 station dump | tee "$OUT/station.txt"

echo "== disconnect"
run iw dev toy0 disconnect
sleep 0.5
run iw dev toy0 link | tee "$OUT/link-after.txt"
kill "$events"

echo "== close and unload at bad moments"
iw dev toy0 scan trigger; ip link set toy0 down           # scan in progress
ip link set toy0 up
iw dev toy0 connect toy-ap; ip link set toy0 down         # connecting
ip link set toy0 up
iw dev toy0 connect toy-ap; iw dev toy0 scan trigger
rmmod toyfmac                                             # both at once
rounds=0
for _ in 1 2 3 4 5; do
    insmod "$ko" && ip link set toy0 up && iw dev toy0 connect -w toy-ap >/dev/null
    iw dev toy0 scan trigger
    rmmod toyfmac && rounds=$((rounds + 1))
done
echo "$rounds" >"$OUT/reload-rounds.txt"
{ lsmod | grep toyfmac; ls /sys/class/ieee80211; } >"$OUT/leftovers.txt"
dmesg | grep -E 'KASAN|BUG:|WARNING:|INFO: |possible recursive|possible circular' >"$OUT/alerts.txt"
echo "done" >"$OUT/finished.txt"
