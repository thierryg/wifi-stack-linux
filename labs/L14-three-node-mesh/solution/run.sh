#!/bin/sh
# L14 solution: a three-node 802.11s mesh whose path changes when the middle
# node goes away.
# SPDX-License-Identifier: BSD-3-Clause
set -eu
HWSIM_ARGS="radios=3"
. labs/common/env.sh
# shellcheck source=labs/L14-three-node-mesh/testbed.sh
. "$LAB/testbed.sh"

echo "## 1. Medium and nodes"
l14_medium 4
l14_nodes
for n in 1 2 3; do
    in_node "$n" iw dev mesh0 mesh join lab-mesh freq 2437 NOHT
done
lab_wait 30 sh -c "[ \$(ip netns exec n1 iw dev mesh0 station dump | grep -c 'plink:.ESTAB') -eq 2 ]"
in_node 1 iw dev mesh0 station dump > "$OUT/peers-n1.txt"
runs "grep -E '^Station|signal:|tx bitrate|plink|metric' $OUT/peers-n1.txt"

echo "## 2. Let the rate control learn each link, then look at the path"
# The airtime metric of a link that carried no unicast frame is a pessimistic
# default. Each pair exchanges frames first, both directions at once.
runs "ip netns exec n1 iw dev mesh0 station dump | grep -E 'Station|metric'"
in_node 1 ping -i 0.02 -c 200 -q 10.14.0.2 >/dev/null || true
in_node 3 ping -i 0.02 -c 200 -q 10.14.0.2 >/dev/null || true
in_node 1 ping -i 0.02 -c 200 -q 10.14.0.3 >/dev/null || true
runs "ip netns exec n1 iw dev mesh0 station dump | grep -E 'Station|metric'"

echo "## 3. Next hop from n1 to n3 during 35 s of traffic; n2 disappears after 16 s"
in_node 1 ping -D -i 0.1 -c 350 10.14.0.3 > "$OUT/ping.txt" & ping=$!
watch_next_hop 64
in_node 1 iw dev mesh0 mpath dump > "$OUT/mpath-before.txt"
cat /sys/kernel/debug/ieee80211/phy1/netdev:mesh0/mesh_stats/fwded_unicast > "$OUT/n2-forwarded.txt"
date +%s.%N > "$OUT/removed-at.txt"
in_node 2 ip link set mesh0 down
watch_next_hop 60
wait "$ping" || true
in_node 1 iw dev mesh0 mpath dump > "$OUT/mpath-after.txt"

printf 'n1=%s\nn2=%s\nn3=%s\n' "$mac1" "$mac2" "$mac3" > "$OUT/nodes.txt"
run cat "$OUT/nodes.txt"
echo "# timeline, one line per change: time, next hop, metric"
awk -F '\t' '$2 != last { print; last = $2 }' "$OUT/next-hop.tsv"
echo "# samples per next hop, before and after the removal"
awk -F '\t' -v t="$(cat "$OUT/removed-at.txt")" '{ n[($1 < t ? "before" : "after") " " $2]++ }
    END { for (k in n) print k, n[k] }' "$OUT/next-hop.tsv" | sort -r
run cat "$OUT/n2-forwarded.txt"
run cat "$OUT/mpath-before.txt"
run cat "$OUT/mpath-after.txt"
runs "tail -3 $OUT/ping.txt"
awk -F '[][]' '/time=/ { if (last && $2 - last > gap) gap = $2 - last; last = $2 }
    END { printf "longest silence: %.1f s\n", gap }' "$OUT/ping.txt"
