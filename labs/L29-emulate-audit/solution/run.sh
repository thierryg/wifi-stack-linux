#!/bin/sh
# Audit the vulnerable parser and prove the fix (completed solution).
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
python3 "$LAB/solution/audit.py" "$OUT/audit.tsv"
cat "$OUT/audit.tsv"
