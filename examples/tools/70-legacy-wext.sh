#!/bin/sh
# 70-legacy-wext.sh - the deprecated Wireless Extensions tools (iwconfig,
# iwlist, iwspy, iwpriv), kept only for the 2.x -> 2026 translation, shown
# beside their modern iw / ip equivalents. WEXT cannot express WPA/HT/VHT/HE or
# mesh; new code must use nl80211 via iw.
# SPDX-License-Identifier: BSD-3-Clause
WIFI_RADIOS=2 . lab/wifi-env.sh

echo "### iwconfig: the WEXT view of the interfaces"
run iwconfig
run iwconfig wlan0

echo
echo "### legacy -> modern equivalents"
echo "# iwconfig wlan0            ->  iw dev wlan0 link / iw dev wlan0 info"
run iw dev wlan0 info
echo
echo "# iwlist wlan0 scan        ->  iw dev wlan0 scan"
wifi_ap wpa2 wlan0 lab-legacy 6 >/dev/null 2>&1
run iwlist wlan1 scanning
echo
echo "# iwlist wlan0 channel     ->  iw dev wlan0 info ; iw phy phy0 channels"
runs 'iwlist wlan1 channel | sed -n "1,8p"'
echo
echo "# iwlist wlan0 frequency/rate/txpower"
runs 'iwlist wlan1 frequency | sed -n "1,6p"'

echo
echo "### iwspy and iwpriv are effectively dead on nl80211 drivers"
run iwspy wlan0
run iwpriv wlan0

echo
echo "### set channel: WEXT 'iwconfig channel' vs modern 'iw set channel'"
echo "# changing type/channel needs the interface down first"
run ip link set wlan1 down
run iw dev wlan1 set type monitor
run ip link set wlan1 up
run iw dev wlan1 set channel 1
run iwconfig wlan1
run ip link set wlan1 down
run iw dev wlan1 set type managed
run ip link set wlan1 up
wifi_stop
