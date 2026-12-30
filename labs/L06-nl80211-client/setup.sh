# setup.sh - two APs to find: a plain one on channel 6, and one on channel 36
# whose SSID holds a terminal escape sequence. Sourced by both run.sh.
# shellcheck shell=sh
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
wifi_ap wpa2 wlan0 lab-one 6
_wifi_hostapd_conf /tmp/ap2.conf open x 36 wlan2
sed -i 's/^ssid=.*/ssid2=P"esc\\x1b[31mred"/' /tmp/ap2.conf
iw reg set US
hostapd -B /tmp/ap2.conf > /tmp/ap2.log 2>&1
lab_wait 15 sh -c 'hostapd_cli -i wlan2 status | grep -q state=ENABLED'
