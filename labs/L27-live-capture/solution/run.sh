#!/bin/sh
# Decode the firmware interface. On hardware you own, capture your own device
# with usbmon first (see README); here we decode the shipped synthetic fallback.
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
CAP="$LAB/sample-usbmon.txt"
[ -f "$OUT/usbmon.txt" ] && CAP="$OUT/usbmon.txt"   # real capture, if present
python3 "$LAB/solution/decode.py" "$CAP" > "$OUT/decoded.tsv"
cat "$OUT/decoded.tsv"
