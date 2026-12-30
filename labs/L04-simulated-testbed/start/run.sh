#!/bin/sh
# Two radios in two network namespaces, a third one as an independent sniffer.
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
# shellcheck disable=SC2034 # used by the steps you add
SSID=lab-testbed

# 1. One namespace per node. The whole phy moves, and its interfaces with it.
lab_ns ap phy0
# TODO 1: a namespace "sta" with phy1

# 2. TODO 2: a monitor interface mon0 on phy2, channel 6, and a capture to
#    $OUT/testbed.pcap that starts before the station does

# 3. Access point
_wifi_hostapd_conf /tmp/ap.conf wpa2 "$SSID" 6 wlan0
ip netns exec ap ip addr add 192.0.2.1/24 dev wlan0
run ip netns exec ap hostapd -B /tmp/ap.conf
lab_wait 10 sh -c 'hostapd_cli -i wlan0 status | grep -q state=ENABLED'

# 4. TODO 3: wpa_supplicant in "sta", address 192.0.2.2/24.
#    Save `wpa_cli status` to $OUT/sta-status.txt

# 5. TODO 4: ping the AP from "sta", output in $OUT/ping.txt

# 6. TODO 5: stop the capture, decrypt it with tshark, and write the ICMP
#    lines to $OUT/decrypted.txt
