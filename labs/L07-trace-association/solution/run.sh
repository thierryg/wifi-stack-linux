#!/bin/sh
# SPDX-License-Identifier: BSD-3-Clause
. "$LAB/record.sh"
python3 "$LAB/solution/timeline.py" "$OUT/trace.txt" "$OUT/wpas.log" "$OUT/offset" > "$OUT/timeline.tsv"
cat "$OUT/timeline.tsv"
