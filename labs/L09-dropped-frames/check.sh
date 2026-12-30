#!/bin/sh
# SPDX-License-Identifier: BSD-3-Clause
PATH=/opt/venv/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin
. labs/common/check-lib.sh
# reason FAULT DIGEST: the answer is compared with a digest, so that reading
# this file does not give the solution away
reason() {
    r=$(awk -F'\t' -v f="$1" '$1 == f && $2 >= 4 { print $3 }' "$OUT/drops.tsv")
    [ -n "$r" ] && [ "$(printf %s "$1:$r" | sha256sum | cut -c1-12)" = "$2" ]
}
criterion "fault A: reason identified" reason A e68b6f334300
criterion "fault B: reason identified" reason B d6fcb4b8d785
criterion "fault C: reason identified" reason C fa8bf07307df
criterion "fault D: reason identified" reason D 0265133db954
criterion "fault E: reason identified" reason E 25c641c29cd5
criterion "fault F: reason identified" reason F 7d530368ab6d
criterion "each answer is backed by a trace" \
    sh -c 'for f in A B C D E F; do grep -q kfree_skb "$0/fault-$f.trace" || exit 1; done' "$OUT"
criterion "the station is still connected" \
    sh -c 'wpa_cli -i wlan1 status | grep -q wpa_state=COMPLETED'
verdict
