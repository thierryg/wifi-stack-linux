#!/bin/sh
# 25-wpa3-owe.sh - the modern key_mgmt modes on mac80211_hwsim: WPA3-SAE
# (Personal) and OWE (Opportunistic Wireless Encryption / "enhanced open"),
# both with PMF (ieee80211w=2) mandatory. Each runs its own AP+STA pair.
# SPDX-License-Identifier: BSD-3-Clause
WIFI_RADIOS=2 . lab/wifi-env.sh

echo "============================================================"
echo "### WPA3-SAE (Personal): SAE handshake + CCMP + PMF"
echo "============================================================"
wifi_ap wpa3 wlan0 lab-wpa3 6
wifi_sta wpa3 wlan1 lab-wpa3
runs 'wpa_cli -i wlan1 status | grep -E "wpa_state|key_mgmt|pairwise_cipher|group_cipher|pmf|mgmt_group"'
run iw dev wlan1 link
echo "--- AP side: the associated SAE station ---"
run hostapd_cli -i wlan0 all_sta
wifi_stop
pkill -x hostapd 2>/dev/null; pkill -x wpa_supplicant 2>/dev/null; sleep 1

echo
echo "============================================================"
echo "### OWE (enhanced open): unauthenticated but encrypted"
echo "============================================================"
_WIFI_HOSTAPD_PIDS="" _WIFI_WPAS_PIDS=""
wifi_ap owe wlan0 lab-owe 6
wifi_sta owe wlan1 lab-owe
runs 'wpa_cli -i wlan1 status | grep -E "wpa_state|key_mgmt|pairwise_cipher|group_cipher|pmf"'
run hostapd_cli -i wlan0 all_sta
wifi_stop
