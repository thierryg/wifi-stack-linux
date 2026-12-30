#!/bin/sh
# Check the results of L11. Reads only what the learner's run wrote to $OUT.
# shellcheck disable=SC2016
. labs/common/check-lib.sh
criterion "station connected with SAE-EXT-KEY to an AP MLD" sh -c '
    grep -qx wpa_state=COMPLETED "$OUT/status.txt" &&
    grep -q "^key_mgmt=SAE-EXT-KEY" "$OUT/status.txt" && grep -q "^ap_mld_addr=" "$OUT/status.txt"'
criterion "two links negotiated, on two different frequencies" sh -c '
    [ "$(grep -c "^link_id=" "$OUT/mlo-status.txt")" -ge 2 ] &&
    [ "$(sed -n "s/^[[:space:]]*freq: //p" "$OUT/iw-link.txt" | sort -u | wc -l)" -ge 2 ]'
criterion "two links active in mac80211" sh -c '
    v=$(cat "$OUT/active-links.txt"); v=$((v)); n=0
    while [ "$v" -gt 0 ]; do n=$((n + (v & 1))); v=$((v >> 1)); done; [ "$n" -ge 2 ]'
# rx_packets, not tx_packets: see "What the counters say" in README.md
criterion "per-link statistics show frames received on both links" awk -F "\t" '
    NR > 1 && $5 > 100 && !seen[$2]++ { n++ } END { exit n < 2 }' "$OUT/links.tsv"
criterion "no packet lost" grep -q " 0% packet loss" "$OUT/ping.txt"
verdict
