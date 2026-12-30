#!/bin/sh
# Count and record the calls made by the transmit path, in three situations.
# SPDX-License-Identifier: BSD-3-Clause
. "$LAB/setup.sh"
N=100

# count CASE NS ADDRESS: send N datagrams, append "case fast normal" to counts
count() {
    # TODO 1: trace the fast path (ieee80211_xmit_fast) and the normal path
    #         (ieee80211_build_hdr) with the function tracer while the
    #         datagrams are sent, and save the trace to $OUT/CASE.trace.
    #         Look in available_filter_functions first: a function that the
    #         compiler inlined cannot be traced by name.
    send "$2" "$3" "$N"
    # TODO 2: count the calls
    printf '%s\t%s\t%s\n' "$1" 0 0 >> "$OUT/counts.tsv"
}

printf 'case\tfast\tnormal\n' > "$OUT/counts.tsv"
count ap-default ap 192.0.2.2
# TODO 3: disable the fast path on phy0 with a fragmentation threshold of 512
count ap-frag ap 192.0.2.2
# TODO 4: remove the threshold
count ap-restored ap 192.0.2.2
# TODO 5: the other direction. Is the result what you expected?
count sta-default sta 192.0.2.1
# TODO 6: record the call tree of one datagram in $OUT/ap-default.graph and
#         $OUT/ap-frag.graph (function_graph tracer, one datagram each)
cat "$OUT/counts.tsv"
