#!/bin/sh
# Do the security policies of the two sides overlap?
# SPDX-License-Identifier: BSD-3-Clause
: "${IF:=wlan0}" "${GW:=10.42.0.1}" "${STALOG:=/tmp/wifi/l20/sta.log}" "${APLOG:=/tmp/wifi/l20/ap.log}"
iw dev "$IF" scan dump | grep -A7 'SSID: gateway\|RSN:' | grep -E 'SSID|RSN|suites|Capabilities:.*MFP'
grep -ho 'skip RSN IE.*' "$STALOG" | sort | uniq -c
line=$(grep -ho 'skip RSN IE - no mgmt.*' "$STALOG" | tail -1)
[ -n "$line" ] || exit 1
echo "network rejected before authentication: $line"
