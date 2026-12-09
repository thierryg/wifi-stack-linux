#!/bin/sh
# 20-wpa-supplicant.sh - wpa_passphrase, the wpa_supplicant config file, and
# wpa_cli driving a WPA2-PSK association against a hostapd AP.
# SPDX-License-Identifier: BSD-3-Clause
WIFI_RADIOS=2 . lab/wifi-env.sh

echo "### wpa_passphrase: generate a hashed PSK network block"
run wpa_passphrase lab-wpa2 labpass123

echo
echo "### the station config we will use"
cat > /tmp/wifi/sta.conf <<'EOF'
ctrl_interface=/run/wpa_supplicant
update_config=1
network={
        ssid="lab-wpa2"
        key_mgmt=WPA-PSK
        psk="labpass123"
        ieee80211w=1
}
EOF
runs 'cat /tmp/wifi/sta.conf'

echo
echo "### start the AP, then wpa_supplicant on wlan1"
wifi_ap wpa2 wlan0 lab-wpa2 6
run wpa_supplicant -B -i wlan1 -c /tmp/wifi/sta.conf
# wait for the association to complete so the status below is the connected state
_wifi_wait "association" 150 \
    sh -c 'wpa_cli -i wlan1 status 2>/dev/null | grep -q wpa_state=COMPLETED'

echo
echo "### wpa_cli: scan, results, status, list_networks"
run wpa_cli -i wlan1 scan
sleep 2
runs 'wpa_cli -i wlan1 scan_results'
runs 'wpa_cli -i wlan1 status'
run wpa_cli -i wlan1 list_networks

echo
echo "### add/select a second network at run time, then reconfigure"
runs 'wpa_cli -i wlan1 add_network'
run wpa_cli -i wlan1 set_network 1 ssid '"lab-open"'
run wpa_cli -i wlan1 set_network 1 key_mgmt NONE
run wpa_cli -i wlan1 list_networks
run wpa_cli -i wlan1 remove_network 1
run wpa_cli -i wlan1 save_config

echo
echo "### MIB / signal poll"
runs 'wpa_cli -i wlan1 signal_poll'
run wpa_cli -i wlan1 terminate
wifi_stop
