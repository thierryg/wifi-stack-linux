#!/bin/sh
# stack-assoc.sh - drive a real WPA2 association through the whole stack on two
# hwsim radios (hostapd AP + wpa_supplicant station) and show the state it
# leaves in nl80211 (iw) and mac80211 debugfs. Runs inside the lab VM.
#   lab/vm.sh "sh examples/stack/stack-assoc.sh" > results/stack-assoc.txt
# SPDX-License-Identifier: BSD-3-Clause
set -u
# shellcheck source=/dev/null
. lab/wifi-env.sh

echo "## bring up an AP on wlan0, capture nl80211 events, associate wlan1"
wifi_ap wpa2 wlan0 lab-assoc 6
# Capture the control-plane trace over the nl80211 mlme/scan multicast groups
# while the station associates (this is the stack's own view of auth/assoc).
iw event -t > /tmp/wifi/ev.txt 2>&1 &
_EVPID=$!
sleep 1
wifi_sta wpa2 wlan1 lab-assoc
sleep 1
kill "$_EVPID" 2>/dev/null

echo; echo "## the association trace as seen on nl80211 (iw event)"
runs "sed -n '1,40p' /tmp/wifi/ev.txt"

echo; echo "## station link seen through nl80211 (GET_STATION)"
run iw dev wlan1 link
run iw dev wlan1 station dump

echo; echo "## the AP's view of the associated station"
runs "iw dev wlan0 station dump | head -40"

echo; echo "## mac80211 debugfs: the station object on the AP side"
runs "for d in /sys/kernel/debug/ieee80211/*/netdev:wlan0/stations/*; do \
echo \"--- \$d\"; for f in aid flags rx_packets tx_packets last_rx airtime \
rc_stats_csv; do [ -e \"\$d/\$f\" ] && printf '%s: %s\\n' \"\$f\" \
\"\$(head -2 \"\$d/\$f\")\"; done; done"

echo; echo "## mac80211 debugfs: TXQ / AQL / airtime fairness at the phy"
runs "for f in aqm aql_txq_limit airtime_flags aql_threshold; do \
p=/sys/kernel/debug/ieee80211/phy0/\$f; [ -e \"\$p\" ] && \
{ echo \"--- \$p\"; head -6 \"\$p\"; }; done"

echo; echo "## the 4-way-handshake result in wpa_supplicant (wpa_cli status)"
# The EAPOL key exchange itself is the control-port traffic in the iw event
# trace above; its negotiated result is visible through the control interface.
runs "wpa_cli -i wlan1 status | grep -E \
'wpa_state|key_mgmt|pairwise_cipher|group_cipher|mgmt_group_cipher|pmf|ssid|freq'"

wifi_stop
