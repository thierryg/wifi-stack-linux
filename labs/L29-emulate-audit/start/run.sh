#!/bin/sh
# Audit the vulnerable parser and prove YOUR fix (start/).
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
python3 "$LAB/start/audit.py" "$OUT/audit.tsv" 2>/dev/null || true
cat "$OUT/audit.tsv" 2>/dev/null
