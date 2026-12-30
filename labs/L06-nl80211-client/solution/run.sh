#!/bin/sh
# SPDX-License-Identifier: BSD-3-Clause
. "$LAB/setup.sh"
# shellcheck disable=SC2046
gcc -Wall -Wextra -O2 -fsanitize=address,undefined -o "$OUT/scan" "$LAB/solution/scan.c" \
    $(pkg-config --cflags --libs libnl-genl-3.0) 2> "$OUT/gcc.log"
cat "$OUT/gcc.log"
iw event -t > "$OUT/events.txt" & events=$!
sleep 0.5
"$OUT/scan" wlan1 > "$OUT/bss.tsv" 2> "$OUT/scan.log"
echo $? > "$OUT/scan.status"
sleep 0.5; kill "$events"
cat "$OUT/scan.log" "$OUT/bss.tsv"
run cat "$OUT/events.txt"
# The failure path: same request, without the capability
runs "setpriv --reuid 65534 --clear-groups $OUT/scan wlan1"
