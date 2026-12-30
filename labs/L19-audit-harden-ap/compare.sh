#!/bin/sh
# compare.sh BEFORE.tsv AFTER.tsv - Markdown table of two ap-audit.sh reports.
# Exit status: number of controls that are still weak (0 = nothing left).
# SPDX-License-Identifier: BSD-3-Clause
awk -F '\t' '
    NR == FNR { s[$1] = $2; e[$1] = $4; next }
    FNR == 1 { print "| ID | Control | Before | After | Evidence after |"; print "|---|---|---|---|---|" }
    { printf "| %s | %s | %s (%s) | %s | %s |\n", $1, $3, s[$1], e[$1], $2, $4
      b += s[$1] == "WEAK"; a += $2 == "WEAK" }
    END { printf "\nWeak controls: %d before, %d after\n", b, a; exit a > 100 ? 100 : a }
' "${1:?BEFORE.tsv}" "${2:?AFTER.tsv}"
