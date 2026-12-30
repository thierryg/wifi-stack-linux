#!/bin/sh
# SPDX-License-Identifier: BSD-3-Clause
PATH=/opt/venv/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin
. labs/common/check-lib.sh

# mostly CASE COLUMN: column (2 fast, 3 normal) has at least 90 calls for the
# 100 datagrams, and the other column less than 15
mostly() {
    awk -F'\t' -v c="$1" -v col="$2" '
        $1 == c && $col >= 90 && $(5 - col) < 15 { ok = 1 } END { exit !ok }' "$OUT/counts.tsv"
}
trace_agrees() {
    [ "$(grep -c ieee80211_xmit_fast "$OUT/ap-default.trace")" -ge 90 ] &&
        [ "$(grep -c ieee80211_build_hdr "$OUT/ap-frag.trace")" -ge 90 ]
}
criterion "default: AP to station takes the fast path" mostly ap-default 2
criterion "threshold set: every frame gets a header from scratch" mostly ap-frag 3
criterion "threshold removed: the fast path is back" mostly ap-restored 2
criterion "station to AP: normal path on this simulated radio" mostly sta-default 3
criterion "the saved traces support the counts" trace_agrees
criterion "call tree of the fast path" \
    sh -c 'grep -q "ieee80211_xmit_fast" "$0" && ! grep -q "ieee80211_build_hdr" "$0"' "$OUT/ap-default.graph"
criterion "call tree of the normal path" grep -q 'ieee80211_build_hdr' "$OUT/ap-frag.graph"
verdict
