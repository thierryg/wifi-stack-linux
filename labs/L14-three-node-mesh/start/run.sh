#!/bin/sh
# L14 start: a mesh in which every node hears every other node equally well.
# SPDX-License-Identifier: BSD-3-Clause
set -eu
HWSIM_ARGS="radios=3"
. labs/common/env.sh
# shellcheck source=labs/L14-three-node-mesh/testbed.sh
. "$LAB/testbed.sh"

# TODO 1: start the simulated medium with a weak link between n1 and n3
#         (l14_medium SNR). Without it, the path is always direct.
l14_nodes
for n in 1 2 3; do
    in_node "$n" iw dev mesh0 mesh join lab-mesh freq 2437 NOHT
done
lab_wait 30 sh -c "[ \$(ip netns exec n1 iw dev mesh0 station dump | grep -c 'plink:.ESTAB') -eq 2 ]"
in_node 1 iw dev mesh0 station dump > "$OUT/peers-n1.txt"

in_node 1 ping -D -i 0.1 -c 100 10.14.0.3 > "$OUT/ping.txt" & ping=$!
watch_next_hop 30
wait "$ping" || true
run tail -3 "$OUT/next-hop.tsv"
printf 'n1=%s\nn2=%s\nn3=%s\n' "$mac1" "$mac2" "$mac3" > "$OUT/nodes.txt"
# TODO 2: while a longer ping runs, save the time in $OUT/removed-at.txt and
#         the forwarding counter of n2 in $OUT/n2-forwarded.txt, take n2 down,
#         and keep watching the next hop
