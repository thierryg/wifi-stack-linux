#!/bin/sh
# SPDX-License-Identifier: BSD-3-Clause
PATH=/opt/venv/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin
. labs/common/check-lib.sh
tl=$OUT/timeline.tsv

# order PATTERN...: the patterns appear in this order (first match after the
# previous one)
order() {
    from=1
    for p in "$@"; do
        n=$(tail -n "+$from" "$tl" | grep -nE "$p" | head -1 | cut -d: -f1)
        [ -n "$n" ] || return 1
        from=$((from + n))
    done
}
annotated() { [ "$(wc -l < "$tl")" -gt 10 ] && awk -F'\t' 'NR > 1 && $4 == "" { bad = 1 } END { exit bad }' "$tl"; }
one_clock() { awk -F'\t' 'NR > 1 && ($1 < 0 || $1 > 60000) { bad = 1 } END { exit bad || NR < 10 }' "$tl"; }
sources() { for s in wpas cfg80211 mac80211; do cut -f2 "$tl" | grep -qx "$s" || return 1; done; }

criterion "daemon, cfg80211, and mac80211 all appear" sources
criterion "every line has an annotation" annotated
criterion "both logs are on one clock" one_clock
criterion "authentication: daemon, then cfg80211, then the driver" \
    order 'SME: Trying to authenticate|-> AUTHENTICATING' 'rdev_auth' 'drv_sta_state 0->1' 'drv_sta_state 1->2'
criterion "association follows authentication" order 'drv_sta_state 1->2' 'rdev_assoc' 'drv_sta_state 2->3'
criterion "the handshake follows association" order 'drv_sta_state 2->3' 'RX message 1' 'EAPOL-Key 2/4' 'RX message 3' 'EAPOL-Key 4/4'
criterion "keys are installed after message 4 is sent" order 'EAPOL-Key 4/4' 'rdev_add_key' 'drv_set_key'
criterion "the port opens last" order 'drv_set_key' 'rdev_change_station' 'drv_sta_state 3->4'
verdict
