#!/bin/sh
# testbed.sh - three mesh radios in three namespaces, on a simulated medium.
#
#        n1 ---- 40 dB ---- n2 ---- 40 dB ---- n3
#         \____________ weak, SNR dB __________/
#
# wmediumd decides which frames arrive, from the signal-to-noise ratio of each
# pair and the rate of each frame. Sourced by run.sh after env.sh.
# SPDX-License-Identifier: BSD-3-Clause

# l14_medium SNR: start wmediumd with this ratio between n1 and n3
l14_medium() {
    cat > "$OUT/wmediumd.cfg" <<EOF
ifaces : {
    ids = [ "42:00:00:00:00:00", "42:00:00:00:01:00", "42:00:00:00:02:00" ];
    links = ( (0, 1, 40), (1, 2, 40), (0, 2, $1) );
};
EOF
    wmediumd -c "$OUT/wmediumd.cfg" > "$OUT/wmediumd.log" 2>&1 &
    wmediumd=$!
    sleep 1; kill -0 "$wmediumd"
}

# in_node N COMMAND...: run COMMAND in the namespace of node N
in_node() { _node=n$1; shift; ip netns exec "$_node" "$@"; }

l14_nodes() {
    for n in 1 2 3; do
        lab_ns "n$n" "phy$((n - 1))"
        in_node "$n" ip link set "wlan$((n - 1))" name mesh0
        in_node "$n" iw dev mesh0 set type mp
        in_node "$n" ip addr add "10.14.0.$n/24" dev mesh0
        in_node "$n" ip link set mesh0 up
    done
    mac1=$(in_node 1 cat /sys/class/net/mesh0/address)
    mac2=$(in_node 2 cat /sys/class/net/mesh0/address)
    mac3=$(in_node 3 cat /sys/class/net/mesh0/address)
    export mac1 mac2 mac3
}

# watch_next_hop SAMPLES: append "time, next hop, metric" of the path from n1
# to n3 to $OUT/next-hop.tsv, four times per second. One look at the path table
# is not enough: HWMP refreshes the path every few seconds and may change it.
watch_next_hop() {
    _i=0
    while [ "$_i" -lt "$1" ]; do
        in_node 1 iw dev mesh0 mpath dump | awk -v d="$mac3" -v t="$(date +%s.%N)" '
            $1 == d { print t "\t" ($8 != "0" ? $2 : "expired") "\t" $5; found = 1 }
            END { if (!found) print t "\tnone\t-" }' >> "$OUT/next-hop.tsv"
        _i=$((_i + 1)); sleep 0.25
    done
}
