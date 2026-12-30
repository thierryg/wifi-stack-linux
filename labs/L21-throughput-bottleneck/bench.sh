#!/bin/sh
# bench.sh DIR - run the experiment plan of DIR on the four scenarios.
#
# DIR/plan.txt lists the knobs to turn, and `repeat N`. Each round measures every
# knob once, so that a slow drift of the host hits them all alike.
# Results: $OUT/results.csv (scenario,knob,round,mbps), then DIR/conclude.py
# writes $OUT/conclusion.tsv from it and from samples/hw-sdio.csv.
# SPDX-License-Identifier: BSD-3-Clause
: "${LAB:?set by labs/common/lab-run.sh}" "${OUT:?set by labs/common/lab-run.sh}"
dir=${1:?usage: bench.sh DIR}
knobs=$(sed -n 's/^knob \([a-z]*\).*/\1/p' "$dir/plan.txt")
rounds=$(sed -n 's/^repeat \([0-9]*\).*/\1/p' "$dir/plan.txt")
echo "scenario,knob,round,mbps" > "$OUT/results.csv"
for s in A B C D; do
    sh "$LAB/scenario.sh" start "$s"
    for round in $(seq "${rounds:-1}"); do
        for k in $knobs; do
            echo "$s,$k,$round,$(sh "$LAB/scenario.sh" measure "$k")" | tee -a "$OUT/results.csv"
        done
    done
    sh "$LAB/scenario.sh" stop
done
grep -v '^#' "$LAB/samples/hw-sdio.csv" | tail -n +2 >> "$OUT/results.csv"
python3 "$dir/conclude.py" "$OUT/results.csv" | tee "$OUT/conclusion.tsv"
