#!/bin/sh
# bench.sh DIR - run DIR/diagnose.sh on the six faults, in a blind order.
#
#   SEED=N    order of the cases (default: the date, so it changes every day)
#
# For each case A-F, DIR/diagnose.sh only gets the name of an evidence file. It
# prints CAUSE<TAB>one line of evidence, and writes its full evidence there.
# Results: answers.tsv, evidence/LETTER.txt, symptoms.txt, and the key.
# SPDX-License-Identifier: BSD-3-Clause
# shellcheck source=labs/common/env.sh
. labs/common/env.sh
dir=${1:?usage: bench.sh DIR}
mkdir -p "$OUT/evidence"
: > "$OUT/answers.tsv"; : > "$OUT/symptoms.txt"
sh "$LAB/case.sh" shuffle "${SEED:-$(date +%Y%m%d)}"
for c in A B C D E F; do
    sh "$LAB/case.sh" start "$c"
    { echo "### case $c"; sh "$LAB/case.sh" symptom; echo; } | tee -a "$OUT/symptoms.txt"
    answer=$(sh "$dir/diagnose.sh" "$OUT/evidence/$c.txt")
    printf '%s\t%s\n' "$c" "$answer" | tee -a "$OUT/answers.tsv"
done
sh "$LAB/case.sh" stop
# Name the injected causes only now
while read -r c n; do
    printf '%s\t%s\n' "$c" "$(sed -n 's/^CAUSE=//p' "$LAB/faults/fault-$n.sh")"
done < "$OUT/key.tsv" > "$OUT/causes.tsv"
