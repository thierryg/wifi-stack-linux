#!/bin/sh
# check.sh - L20: each root cause is right and backed by the right evidence.
# SPDX-License-Identifier: BSD-3-Clause
# shellcheck source=labs/common/check-lib.sh
. labs/common/check-lib.sh

# What the evidence of each cause must show, whatever command produced it
proof() {
    case $1 in
        rfkill)     echo 'blocked: yes' ;;
        regulatory) echo '\[13\].*disabled' ;;
        pmf)        echo 'MFP-required|AP requires it' ;;
        psk)        echo 'invalid MIC|POSSIBLE-PSK-MISMATCH' ;;
        address)    echo 'inet 10\.24\.' ;;
        medium)     echo 'tx (retries|failed):[[:space:]]*[1-9]' ;;
    esac
}
right() { [ "$(awk -F '\t' -v c="$1" '$1 == c { print $2 }' "$OUT/answers.tsv")" = "$2" ]; }
[ -s "$OUT/causes.tsv" ] || { echo "FAIL: no case was run"; exit 1; }
while read -r c cause; do
    criterion "case $c: root cause" right "$c" "$cause"
    criterion "case $c: evidence" grep -qE "$(proof "$cause")" "$OUT/evidence/$c.txt"
done < "$OUT/causes.tsv"
verdict
