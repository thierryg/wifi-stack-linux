#!/bin/sh
# Generate the synthetic image, then identify it with the completed script.
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
python3 "$LAB/gen.py" "$OUT/image.bin"
python3 "$LAB/solution/identify.py" "$OUT/image.bin" "$OUT/image.tsv"
cat "$OUT/image.tsv"
