#!/bin/sh
# Generate the synthetic container, then parse it with YOUR walker (start/).
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
python3 "$LAB/gen.py" "$OUT/fw.bin"
python3 "$LAB/start/parse.py" "$OUT/fw.bin" > "$OUT/records.tsv" 2>/dev/null || true
cat "$OUT/records.tsv"
