# setup.sh - AP on wlan0 and station on wlan1 with WPA3 (so management frames
# are protected), a sniffer and injector on wlan2, and one genuine encrypted
# exchange in /tmp/genuine.pcap. Sourced by start/run.sh and solution/run.sh.
# shellcheck shell=sh
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
LAB_AP=$(cat /sys/class/net/wlan0/address) LAB_STA=$(cat /sys/class/net/wlan1/address)
export LAB_AP LAB_STA
ip link set wlan2 down
iw phy phy2 interface add mon0 type monitor
ip link set mon0 up
iw dev mon0 set channel 6
lab_ns sta phy1
wifi_ap wpa3 wlan0 lab-drops 6
_wifi_wpas_conf /tmp/sta.conf wpa3 lab-drops
ip addr add 192.0.2.1/24 dev wlan0
ip netns exec sta ip addr add 192.0.2.2/24 dev wlan1
tcpdump -i mon0 --immediate-mode -U -w /tmp/genuine.pcap 2> /tmp/tcpdump.log & sniffer=$!
lab_wait 10 grep -q 'listening on' /tmp/tcpdump.log
ip netns exec sta wpa_supplicant -B -i wlan1 -c /tmp/sta.conf > /tmp/wpas.log
lab_wait 30 sh -c 'wpa_cli -i wlan1 status | grep -q wpa_state=COMPLETED'
ip netns exec sta ping -q -c 5 -i 0.05 192.0.2.1 | tail -2
lab_wait 10 sh -c 'tshark -r /tmp/genuine.pcap -Y "wlan.fc.type_subtype == 0x28 && wlan.fc.protected == 1 && wlan.fc.tods == 1" 2>/dev/null | grep -q .'
kill "$sniffer"; wait "$sniffer"
