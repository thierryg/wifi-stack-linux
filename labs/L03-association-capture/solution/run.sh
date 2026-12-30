#!/bin/sh
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
python3 "$LAB/solution/label.py" "$LAB/association.pcapng" > "$OUT/labels.tsv"
cat "$OUT/labels.tsv"
