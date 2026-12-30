#!/bin/sh
# Generate the synthetic capture, then dissect with YOUR dissector (start/).
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
python3 "$LAB/gen.py" "$OUT/capture.bin"
python3 "$LAB/start/dissect.py" "$OUT/capture.bin" > "$OUT/frames.tsv" 2>/dev/null || true
cat "$OUT/frames.tsv"
