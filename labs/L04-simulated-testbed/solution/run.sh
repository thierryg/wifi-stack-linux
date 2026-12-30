#!/bin/sh
# Two radios in two network namespaces, a third one as an independent sniffer.
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
SSID=lab-testbed

# 1. One namespace per node. The whole phy moves, and its interfaces with it.
lab_ns ap phy0
lab_ns sta phy1
run iw dev
run ip netns exec ap iw dev

# 2. Sniffer on the third radio, on the AP's channel, before anything is sent
ip link set wlan2 down
iw phy phy2 interface add mon0 type monitor
ip link set mon0 up
run iw dev mon0 set channel 6
tcpdump -i mon0 --immediate-mode -U -w "$OUT/testbed.pcap" 2> "$OUT/tcpdump.log" &
sniffer=$!
lab_wait 10 grep -q 'listening on' "$OUT/tcpdump.log"

# 3. Access point
_wifi_hostapd_conf /tmp/ap.conf wpa2 "$SSID" 6 wlan0
ip netns exec ap ip addr add 192.0.2.1/24 dev wlan0
run ip netns exec ap hostapd -B /tmp/ap.conf
lab_wait 10 sh -c 'hostapd_cli -i wlan0 status | grep -q state=ENABLED'

# 4. Station
_wifi_wpas_conf /tmp/sta.conf wpa2 "$SSID"
ip netns exec sta ip addr add 192.0.2.2/24 dev wlan1
run ip netns exec sta wpa_supplicant -B -i wlan1 -c /tmp/sta.conf
lab_wait 30 sh -c 'wpa_cli -i wlan1 status | grep -q wpa_state=COMPLETED'
wpa_cli -i wlan1 status > "$OUT/sta-status.txt"
ip netns exec sta iw dev wlan1 link > "$OUT/sta-link.txt"

# 5. Traffic
run ip netns exec sta ping -c 5 -i 0.2 192.0.2.1 | tee "$OUT/ping.txt"
sleep 0.5
kill "$sniffer"; wait "$sniffer"

# 6. Decrypt our own traffic: passphrase, SSID, and a captured handshake
tshark -r "$OUT/testbed.pcap" -o wlan.enable_decryption:TRUE \
    -o "uat:80211_keys:\"wpa-pwd\",\"$WIFI_PSK:$SSID\"" -Y icmp \
    > "$OUT/decrypted.txt" 2>/dev/null
run head -4 "$OUT/decrypted.txt"
runs "tshark -r $OUT/testbed.pcap -Y eapol 2>/dev/null"
runs "tshark -r $OUT/testbed.pcap -Y icmp 2>/dev/null | wc -l"
