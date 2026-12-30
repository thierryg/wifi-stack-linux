#!/bin/sh
# Generate the synthetic capture, then dissect it with the completed dissector.
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
python3 "$LAB/gen.py" "$OUT/capture.bin"
python3 "$LAB/solution/dissect.py" "$OUT/capture.bin" > "$OUT/frames.tsv"
cat "$OUT/frames.tsv"
