#!/bin/sh
# Generate the synthetic container, then parse it with the completed walker.
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
python3 "$LAB/gen.py" "$OUT/fw.bin"
python3 "$LAB/solution/parse.py" "$OUT/fw.bin" > "$OUT/records.tsv"
cat "$OUT/records.tsv"
