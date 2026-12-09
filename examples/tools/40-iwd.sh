#!/bin/sh
# 40-iwd.sh - iwd (iNet wireless daemon) and its client iwctl. iwd is the
# alternative to wpa_supplicant: one small daemon, a D-Bus API, its own network
# store and a built-in DHCP client, so a station comes fully up on its own.
#
# The hostapd AP (with a dnsmasq DHCP server) runs in a separate network
# namespace, so iwd in the root namespace manages only wlan1; the two radios
# still share the mac80211_hwsim medium, so the association is real.
# SPDX-License-Identifier: BSD-3-Clause
WIFI_RADIOS=2 . lab/wifi-env.sh

echo "### AP + DHCP in their own netns"
wifi_ap_netns wpa2 lab-iwd 6

echo
echo "### pre-provision the PSK (what 'iwctl --passphrase ... connect' writes)"
mkdir -p /var/lib/iwd
cat > /var/lib/iwd/lab-iwd.psk <<EOF
[Security]
Passphrase=$WIFI_PSK
EOF
runs 'cat /var/lib/iwd/lab-iwd.psk'

echo
echo "### start iwd (root netns: it sees only wlan1)"
wifi_sta_iwd

echo
echo "### iwctl: device and adapter lists"
run iwctl device list
run iwctl adapter list

echo
echo "### iwd auto-scans on power-up; after it settles, list the networks"
sleep 6
run iwctl station wlan1 get-networks

echo
echo "### connect, then show the station and known networks"
run iwctl station wlan1 connect lab-iwd
sleep 5
run iwctl station wlan1 show
run iwctl known-networks list
runs 'ip -brief addr show wlan1'

echo
echo "### iwd exposes the same state over D-Bus"
runs 'busctl --system tree net.connman.iwd | sed -n "1,12p"'

iwctl station wlan1 disconnect >/dev/null 2>&1
wifi_stop
