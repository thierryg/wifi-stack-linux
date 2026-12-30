#!/bin/sh
# Count and record the calls made by the transmit path, in three situations.
# SPDX-License-Identifier: BSD-3-Clause
. "$LAB/setup.sh"
T=/sys/kernel/tracing
N=100

# Can the tracer see both functions? A static function with one caller is
# usually inlined: ieee80211_xmit_fast() is, so trace the function it calls.
runs "grep -E '^(__)?ieee80211_(xmit_fast|build_hdr) ' $T/available_filter_functions"
functions='__ieee80211_xmit_fast ieee80211_build_hdr'

# count CASE NS ADDRESS: send N datagrams, append "case fast normal" to counts
count() {
    trace-cmd reset >/dev/null 2>&1
    # shellcheck disable=SC2046
    trace-cmd start -p function $(printf -- '-l %s ' $functions) >/dev/null 2>&1
    send "$2" "$3" "$N"
    trace-cmd stop
    trace-cmd show | grep -v '^#' > "$OUT/$1.trace"
    printf '%s\t%s\t%s\n' "$1" "$(grep -c 'ieee80211_xmit_fast' "$OUT/$1.trace")" \
        "$(grep -c 'ieee80211_build_hdr' "$OUT/$1.trace")" >> "$OUT/counts.tsv"
}
# graph CASE NS ADDRESS: the call tree of one datagram
graph() {
    trace-cmd reset >/dev/null 2>&1
    trace-cmd start -p function_graph -g ieee80211_subif_start_xmit --max-graph-depth 4 \
        -O nofuncgraph-irqs >/dev/null 2>&1
    send "$2" "$3" 1
    trace-cmd stop
    trace-cmd show | grep -v '^#' > "$OUT/$1.graph"
}

printf 'case\tfast\tnormal\n' > "$OUT/counts.tsv"
count ap-default ap 192.0.2.2
graph ap-default ap 192.0.2.2

# A fragmentation threshold on the phy clears sta->fast_tx for every station
run ip netns exec ap iw phy phy0 set frag 512
count ap-frag ap 192.0.2.2
graph ap-frag ap 192.0.2.2
run ip netns exec ap iw phy phy0 set frag off
count ap-restored ap 192.0.2.2

# The other direction, with default settings
count sta-default sta 192.0.2.1
trace-cmd reset >/dev/null 2>&1
run cat "$OUT/counts.tsv"
runs "head -3 $OUT/ap-default.trace"
runs "head -60 $OUT/ap-default.graph"
runs "head -90 $OUT/ap-frag.graph"
# Why the station differs: SUPPORTS_PS without SUPPORTS_DYNAMIC_PS
runs "grep -E 'FAST|_PS$' /sys/kernel/debug/ieee80211/phy1/hwflags"
