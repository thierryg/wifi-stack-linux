#!/bin/sh
# check.sh - L21: the limiting layer is right, and the measurements support it.
# SPDX-License-Identifier: BSD-3-Clause
# shellcheck source=labs/common/check-lib.sh
. labs/common/check-lib.sh
r=$OUT/results.csv c=$OUT/conclusion.tsv
rounds() { awk -F , -v s="$1" -v k="$2" '$1 == s && $2 == k && $4 > 0 { n++ } END { print n + 0 }' "$r"; }
median() { awk -F , -v s="$1" -v k="$2" '$1 == s && $2 == k { print $4 }' "$r" | sort -n | awk '{ a[NR] = $1 } END { print a[int((NR + 1) / 2)] }'; }
says() { [ "$(awk -F '\t' -v s="$1" '$1 == s { print $2 }' "$c")" = "$2" ]; }
# Recomputed here from the raw runs: the knob changes throughput by 1.4 or more
sensitive() {
    awk -v b="$(median "$1" base)" -v k="$(median "$1" "$2")" \
        'BEGIN { if (b <= 0 || k <= 0) exit 1; e = k / b; if (e < 1) e = 1 / e; exit !(e >= 1.4) }'
}
planned() {
    for s in A B C D; do for k in base cpu air bus window; do
        [ "$(rounds "$s" "$k")" -ge 2 ] || return 1
    done; done
}
criterion "every knob was measured at least twice in every scenario" planned
while read -r s layer; do
    criterion "scenario $s: limiting layer identified" says "$s" "$layer"
    criterion "scenario $s: the raw measurements show the sensitivity" sensitive "$s" "$layer"
done <<'EOF'
A air
B bus
C window
D cpu
EOF
criterion "synthetic hardware data set: limiting layer identified" says HW bus
verdict
