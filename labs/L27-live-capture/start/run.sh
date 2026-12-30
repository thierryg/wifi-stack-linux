#!/bin/sh
# Decode the firmware interface with YOUR decoder (start/), synthetic fallback.
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
CAP="$LAB/sample-usbmon.txt"
[ -f "$OUT/usbmon.txt" ] && CAP="$OUT/usbmon.txt"
python3 "$LAB/start/decode.py" "$CAP" > "$OUT/decoded.tsv" 2>/dev/null || true
cat "$OUT/decoded.tsv"
