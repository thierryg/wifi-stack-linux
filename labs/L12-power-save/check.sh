#!/bin/sh
# Check the results of L12, from hardware or from the fallback data.
# Reads only what the learner's run wrote to $OUT.
# shellcheck disable=SC2016
. labs/common/check-lib.sh
f=$OUT/dtim.tsv w=$OUT/wakeup.tsv
# med KIND PS DTIM: the median delay, in tenths of a millisecond, or nothing
med() { awk -F '\t' -v k="$1" -v p="$2" -v d="$3" \
    '$2 == k && $3 == p && $4 == d && $5 >= 10 { printf "%d", $6 * 10; exit }' "$f"; }
# longer A B: A is at least 1.5 times B and both exist
longer() { [ -n "$1" ] && [ -n "$2" ] && [ $(($1 * 2)) -ge $(($2 * 3)) ]; }
criterion "every row names its source: measured or simulated" awk -F '\t' '
    NR > 1 { n++; if ($1 != "measured" && $1 != "simulated") bad = 1 } END { exit bad || !n }' "$f"
criterion "power save delays unicast frames" longer "$(med unicast on 1)" "$(med unicast off 1)"
criterion "power save delays broadcast frames" longer "$(med broadcast on 1)" "$(med broadcast off 1)"
criterion "the delay grows with the DTIM period: 3 against 1" longer "$(med broadcast on 3)" "$(med broadcast on 1)"
criterion "the delay grows with the DTIM period: 10 against 3" longer "$(med broadcast on 10)" "$(med broadcast on 3)"
criterion "wake-up reasons documented: at least three different ones" awk -F '\t' '
    NR > 1 && $3 != "" && !seen[$3]++ { n++ } END { exit n < 3 }' "$w"
criterion "the wake-up report says measured or synthetic" awk -F '\t' '
    NR > 1 { n++; if ($1 != "measured" && $1 != "synthetic") bad = 1 } END { exit bad || !n }' "$w"
verdict
