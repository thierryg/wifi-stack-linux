#!/bin/sh
# Is the network on a channel this regulatory domain forbids?
# SPDX-License-Identifier: BSD-3-Clause
: "${IF:=wlan0}" "${GW:=10.42.0.1}" "${STALOG:=/tmp/wifi/l20/sta.log}" "${APLOG:=/tmp/wifi/l20/ap.log}"
# A site survey, or the label of the AP, gives the channel it really uses
chan=$(ip netns exec apns iw dev wlan1 info | sed -n 's/.*channel \([0-9]*\) .*/\1/p')
phy=$(cat "/sys/class/net/$IF/phy80211/name")
country=$(iw reg get | sed -n 's/^country \(..\).*/\1/p' | head -1)
echo "regulatory domain: $country, AP channel: ${chan:-none}"
line=$(iw phy "$phy" channels | grep "\[${chan:-none}\]" | head -1)
echo "$line"
echo "$line" | grep -q disabled || exit 1
echo "channel $chan is disabled in $country: the station never scans it"
