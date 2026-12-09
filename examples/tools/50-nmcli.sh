#!/bin/sh
# 50-nmcli.sh - NetworkManager driven from nmcli: radio state, device list,
# scan, connect to a WPA2 AP (with DHCP), and inspect the resulting connection
# profile. NetworkManager here uses wpa_supplicant as its backend. The hostapd
# AP + dnsmasq run in a separate netns so NM manages only wlan1.
# SPDX-License-Identifier: BSD-3-Clause
WIFI_RADIOS=2 . lab/wifi-env.sh

echo "### AP + DHCP in their own netns"
wifi_ap_netns wpa2 lab-nm 6

echo
echo "### start NetworkManager (wpa_supplicant backend)"
wifi_nm
sleep 2

echo
echo "### nmcli: general, radio and device status"
run nmcli --version
run nmcli general status
run nmcli radio
run nmcli device status

echo
echo "### scan and list access points (retry until the AP is seen)"
_i=0
while [ "$_i" -lt 10 ]; do
    nmcli device wifi rescan >/dev/null 2>&1
    sleep 2
    nmcli -f SSID device wifi list 2>/dev/null | grep -q lab-nm && break
    _i=$((_i + 1))
done
runs 'nmcli -f SSID,MODE,CHAN,SIGNAL,SECURITY device wifi list'

echo
echo "### connect to the WPA2 AP (gets a DHCP lease from the netns dnsmasq)"
run nmcli device wifi connect lab-nm password "$WIFI_PSK"
sleep 2
run nmcli -f GENERAL.STATE,GENERAL.CONNECTION,IP4.ADDRESS device show wlan1
runs 'nmcli connection show'

echo
echo "### the 802-11-wireless-security settings of the new profile"
runs 'nmcli -f 802-11-wireless.ssid,802-11-wireless-security.key-mgmt connection show lab-nm'

echo
echo "### a SAE (WPA3) profile can be created without connecting"
run nmcli connection add type wifi ifname wlan1 con-name wpa3-demo ssid lab-wpa3
run nmcli connection modify wpa3-demo wifi-sec.key-mgmt sae wifi-sec.psk "$WIFI_PSK"
runs 'nmcli -f 802-11-wireless-security.key-mgmt connection show wpa3-demo'

wifi_stop
