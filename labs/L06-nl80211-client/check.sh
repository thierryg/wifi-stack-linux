#!/bin/sh
# shellcheck disable=SC2016 # the inner sh expands $0 and $1
# SPDX-License-Identifier: BSD-3-Clause
PATH=/opt/venv/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin
. labs/common/check-lib.sh
# bss IFACE FREQ SSID: the AP on IFACE is listed with these values
bss() {
    mac=$(cat "/sys/class/net/$1/address")
    awk -F'\t' -v m="$mac" -v f="$2" '$1 == m && $2 == f && $3 < 0 { print $4 }' "$OUT/bss.tsv" |
        grep -qxF "$3"
}
criterion "the client compiles without a warning" \
    sh -c '[ -x "$0/scan" ] && [ ! -s "$0/gcc.log" ]' "$OUT"
criterion "the client exits with status 0" grep -qx 0 "$OUT/scan.status"
criterion "a scan was triggered on wlan1" grep -q 'wlan1.*scan started' "$OUT/events.txt"
criterion "the client ran until the scan finished" \
    sh -c 'grep -q "wlan1.*scan finished" "$0" && [ "$(wc -l < "$1")" -gt 1 ]' "$OUT/events.txt" "$OUT/bss.tsv"
criterion "the AP on wlan0 is listed: 2437 MHz, lab-one" bss wlan0 2437 lab-one
criterion "the AP on wlan2 is listed, with its SSID escaped" bss wlan2 5180 'esc\x1b[31mred'
criterion "no control character reaches the terminal" \
    sh -c '[ "$(wc -l < "$0")" -gt 1 ] && ! tr -d "\t\n" < "$0" | grep -q "[[:cntrl:]]"' "$OUT/bss.tsv"
verdict
