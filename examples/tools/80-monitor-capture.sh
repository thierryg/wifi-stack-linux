#!/bin/sh
# 80-monitor-capture.sh - monitor mode and capture (cross-ref the capture
# chapter): a dedicated monitor vif, airmon-ng, ethtool chipset identification,
# then tcpdump and tshark decoding real beacons that hostapd emits over the
# mac80211_hwsim medium.
# SPDX-License-Identifier: BSD-3-Clause
WIFI_RADIOS=2 . lab/wifi-env.sh

echo "### identify the radio/driver (ethtool, sysfs)"
run ethtool -i wlan0
runs 'readlink -f /sys/class/net/wlan0/device/driver'
runs 'iw dev wlan0 info | grep -E "wiphy|type|addr"'

echo
echo "### start a hostapd AP on wlan0 (channel 6) as a frame source"
wifi_ap open wlan0 lab-mon 6

echo
echo "### a dedicated monitor vif on phy1, tuned to channel 6"
iw dev wlan1 del 2>/dev/null
run iw phy phy1 interface add mon0 type monitor
run ip link set mon0 up
run iw dev mon0 set channel 6
run iw dev mon0 info

echo
echo "### tcpdump: beacons with radiotap on the monitor interface"
runs 'timeout 4 tcpdump -i mon0 -c 5 -ne type mgt subtype beacon 2>/dev/null'

echo
echo "### tshark: decode the same frames (type/subtype, SSID, radiotap)"
runs 'timeout 6 tshark -i mon0 -c 3 -Y wlan.fc.type_subtype==0x08 \
  -T fields -e wlan.sa -e wlan.ssid -e radiotap.channel.freq 2>/dev/null'

echo
echo "### airmon-ng view of the same stack"
run airmon-ng
wifi_stop
