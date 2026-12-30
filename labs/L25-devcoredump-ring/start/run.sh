#!/bin/sh
# Generate the synthetic devcoredump, then recover with YOUR parser (start/).
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
python3 "$LAB/gen.py" "$OUT/dump.bin"
python3 "$LAB/start/parse.py" "$OUT/dump.bin" "$OUT/error.tsv" "$OUT/commands.tsv" 2>/dev/null || true
echo "error:"; cat "$OUT/error.tsv" 2>/dev/null
echo "commands:"; cat "$OUT/commands.tsv" 2>/dev/null
