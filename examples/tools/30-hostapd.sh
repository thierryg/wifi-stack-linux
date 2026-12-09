#!/bin/sh
# 30-hostapd.sh - hostapd as a full access point and 802.1X authenticator, and
# hostapd_cli controlling it live: status, station list, deauthenticate,
# channel switch (CSA). A real WPA2-PSK STA associates so there is a client to
# act on.
# SPDX-License-Identifier: BSD-3-Clause
WIFI_RADIOS=2 . lab/wifi-env.sh

echo "### the hostapd.conf the lab generates for a WPA2-PSK AP"
wifi_ap wpa2 wlan0 lab-ap 6
runs 'cat /tmp/wifi/hostapd-wlan0.conf'

echo
echo "### bring up a station so the AP has a client"
wifi_sta wpa2 wlan1 lab-ap

echo
echo "### hostapd_cli: status, config, interfaces"
runs 'hostapd_cli -i wlan0 status | sed -n "1,25p"'
run hostapd_cli -i wlan0 get_config
run hostapd_cli -i wlan0 interface

echo
echo "### the associated stations"
run hostapd_cli -i wlan0 all_sta
runs 'hostapd_cli -i wlan0 list_sta'

echo
echo "### deauthenticate the station (it will try to reassociate afterwards)"
STA=$(hostapd_cli -i wlan0 list_sta | head -1)
run hostapd_cli -i wlan0 deauthenticate "$STA"
sleep 1
runs 'hostapd_cli -i wlan0 all_sta | head -2'

echo
echo "### channel switch announcement (CSA) to channel 11 (2462 MHz)"
run hostapd_cli -i wlan0 chan_switch 5 2462
sleep 1
runs 'hostapd_cli -i wlan0 status | grep -E "^channel|^freq"'
wifi_stop
