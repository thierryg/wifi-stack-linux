#!/bin/sh
# Generate the synthetic devcoredump, then recover the error and the ring.
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
python3 "$LAB/gen.py" "$OUT/dump.bin"
python3 "$LAB/solution/parse.py" "$OUT/dump.bin" "$OUT/error.tsv" "$OUT/commands.tsv"
echo "error:"; cat "$OUT/error.tsv"
echo "commands:"; cat "$OUT/commands.tsv"
