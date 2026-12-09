#!/bin/sh
# 10-iw.sh - iw, the nl80211 command-line front end: enumerate PHYs and
# interfaces, read capabilities, scan, dump stations/survey, change interface
# type, query the regulatory domain. Two radios: an AP on wlan0 so wlan1 has
# something to scan and associate with.
# SPDX-License-Identifier: BSD-3-Clause
WIFI_RADIOS=2 . lab/wifi-env.sh

echo "### enumerate radios and interfaces"
run iw dev
runs 'iw phy phy0 info | sed -n "1,40p"'

echo
echo "### regulatory domain"
run iw reg get

echo
echo "### bring up an AP on wlan0, then scan from wlan1"
wifi_ap wpa2 wlan0 lab-iw 6
runs 'iw dev wlan1 scan | sed -n "1,30p"'

echo
echo "### associate wlan1 and inspect the link"
wifi_sta wpa2 wlan1 lab-iw
run iw dev wlan1 link
run iw dev wlan1 station dump
run iw dev wlan0 station dump
run iw dev wlan1 survey dump

echo
echo "### interface type and a dedicated monitor vif"
run iw dev wlan1 info
iw phy phy1 interface add mon1 type monitor 2>/dev/null
run ip link set mon1 up
run iw dev mon1 info
run iw dev mon1 del

echo
echo "### low-level: nl80211 events captured during a scan on wlan1"
timeout 4 iw event -t > /tmp/wifi/events.txt 2>&1 &
_evpid=$!
sleep 0.5
iw dev wlan1 scan trigger >/dev/null 2>&1
wait "$_evpid" 2>/dev/null
runs 'sed -n "1,8p" /tmp/wifi/events.txt'

wifi_stop
