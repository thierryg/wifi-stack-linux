#!/bin/sh
# Is the radio allowed to transmit at all?
# SPDX-License-Identifier: BSD-3-Clause
: "${IF:=wlan0}" "${GW:=10.42.0.1}" "${STALOG:=/tmp/wifi/l20/sta.log}" "${APLOG:=/tmp/wifi/l20/ap.log}"
phy=$(cat "/sys/class/net/$IF/phy80211/name")
state=$(for r in "/sys/class/ieee80211/$phy"/rfkill*; do rfkill list "$(cat "$r/index")"; done)
echo "$state"
echo "$state" | grep -q 'blocked: yes' || exit 1
echo "$phy is blocked: $(echo "$state" | grep 'blocked: yes' | paste -sd, - | tr -d '\t')"
