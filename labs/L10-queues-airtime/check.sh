#!/bin/sh
# Check the results of L10, from hardware or from the simulated fallback.
# Reads only what the learner's run wrote to $OUT.
# shellcheck disable=SC2016
. labs/common/check-lib.sh
f=$OUT/latency.tsv; export f
criterion "every row names its source: measured or simulated" awk -F "\t" '
    NR > 1 { n++; if ($1 != "measured" && $1 != "simulated") bad = 1 } END { exit bad || !n }' "$f"
criterion "reference latency without load" awk -F "\t" '$2 == "idle" && $3 > 0 { ok = 1 } END { exit !ok }' "$f"
criterion "latency under load with two airtime settings, same source" awk -F "\t" '
    NR > 1 && $2 != "idle" && $4 > 0 && !seen[$1, $2]++ { n[$1]++ } END { for (s in n) if (n[s] >= 2) ok = 1; exit !ok }' "$f"
criterion "at least 20 replies behind each figure" sh -c '
    n=0; for p in "$OUT"/ping-*.txt; do [ "$(grep -c "time=" "$p")" -ge 20 ] || exit 1; n=$((n + 1)); done; [ $n -ge 3 ]'
criterion "the two settings differ by 20% or more at the 95th percentile" awk -F "\t" '
    NR > 1 && $2 != "idle" { if (!min || $4 < min) min = $4; if ($4 > max) max = $4 } END { exit !(min && max >= 1.2 * min) }' "$f"
criterion "pending airtime recorded for both settings" sh -c '
    [ "$(cat "$OUT"/aql-pending-*.txt | grep -c "^total")" -ge 3 ]'
criterion "conclusion written, and it says where the data comes from" \
    grep -Eqi "measured|simulated" "$OUT/conclusion.txt"
verdict
