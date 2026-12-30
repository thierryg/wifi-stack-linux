#!/bin/sh
# Generate the synthetic image, then identify it with YOUR script (start/).
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
python3 "$LAB/gen.py" "$OUT/image.bin"
python3 "$LAB/start/identify.py" "$OUT/image.bin" "$OUT/image.tsv" 2>/dev/null || true
cat "$OUT/image.tsv" 2>/dev/null
