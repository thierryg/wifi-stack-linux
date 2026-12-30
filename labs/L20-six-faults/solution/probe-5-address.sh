#!/bin/sh
# Associated and authorized: can the IP layer reach the gateway?
# SPDX-License-Identifier: BSD-3-Clause
: "${IF:=wlan0}" "${GW:=10.42.0.1}" "${STALOG:=/tmp/wifi/l20/sta.log}" "${APLOG:=/tmp/wifi/l20/ap.log}"
wpa_cli -i "$IF" status | grep -E '^(wpa_state|ip_address)='
ip -4 addr show dev "$IF" | grep inet
ip route get "$GW"
wpa_cli -i "$IF" status | grep -q wpa_state=COMPLETED || exit 1
ip route get "$GW" 2>/dev/null | grep -q "dev $IF" && exit 1
echo "link up, but no route to $GW through $IF ($(ip -4 -o addr show dev "$IF" | awk '{ print $4 }'))"
