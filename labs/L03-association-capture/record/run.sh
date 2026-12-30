#!/bin/sh
# record/run.sh - record association.pcapng again, in the lab VM (trainers only):
#
#   labs/common/lab-run.sh L03 record
#   cp build/labs/L03/association.pcapng labs/L03-association-capture/
#
# The new capture has other frame numbers: update expected.tsv as well.
# hwsim0 is the monitor of the simulated medium: it also shows ACK frames.
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
lab_ns sta phy1
wifi_ap wpa3 wlan0 lab-sae 6
ip addr add 192.0.2.1/24 dev wlan0
ip netns exec sta ip addr add 192.0.2.2/24 dev wlan1
ip link set hwsim0 up
tcpdump -i hwsim0 -U -w /tmp/raw.pcap 2> /tmp/tcpdump.log & sniffer=$!
lab_wait 10 grep -q 'listening on' /tmp/tcpdump.log
_wifi_wpas_conf /tmp/sta.conf wpa3 lab-sae
sed -i '/ssid=/a\        scan_freq=2437' /tmp/sta.conf
ip netns exec sta wpa_supplicant -B -i wlan1 -c /tmp/sta.conf
lab_wait 30 sh -c 'wpa_cli -i wlan1 status | grep -q wpa_state=COMPLETED'
ip netns exec sta ping -c 2 -i 0.3 192.0.2.1
wpa_cli -i wlan1 disconnect
sleep 0.5
kill "$sniffer"; wait "$sniffer"
# Keep two beacons, and no IPv6 or multicast noise
tshark -r /tmp/raw.pcap -Y '!(wlan.fc.type_subtype == 8 && frame.number > 2)' \
    -w "$OUT/association.pcapng" 2>/dev/null
tshark -r "$OUT/association.pcapng" 2>/dev/null
