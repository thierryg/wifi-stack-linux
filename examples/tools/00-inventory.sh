#!/bin/sh
# 00-inventory.sh - versions of the kernel and every command-line Wi-Fi tool of
# Chapter 15, as installed in the lab image. No radios needed.
# SPDX-License-Identifier: BSD-3-Clause
WIFI_RADIOS=1 . lab/wifi-env.sh
run uname -r
run iw --version
runs 'wpa_supplicant -v | sed -n 1,2p'
runs 'hostapd -v 2>&1 | sed -n 1,2p'
run /usr/libexec/iwd --version
run NetworkManager --version
run nmcli --version
run rfkill --version
for t in iw wpa_supplicant wpa_cli wpa_passphrase hostapd hostapd_cli iwctl iwd \
         nmcli nmtui rfkill ip bridge iwconfig iwlist iwspy iwpriv ethtool \
         dnsmasq dhclient dhcpcd wpa_gui macchanger \
         tcpdump tshark dumpcap editcap mergecap capinfos text2pcap tcpreplay \
         airmon-ng airodump-ng aireplay-ng aircrack-ng airbase-ng \
         hcxdumptool hcxpcapngtool wlancap2wpasec mdk4 reaver bully wash \
         bettercap nmap scapy regdbdump crda; do
    p=$(command -v "$t" 2>/dev/null || ls /usr/libexec/iwd/"$t" 2>/dev/null)
    printf '%-16s %s\n' "$t" "${p:-not installed}"
done
# shellcheck disable=SC2016
runs 'dpkg-query -W -f "\${Package} \${Version}\n" iw wpasupplicant hostapd iwd \
  network-manager wireless-regdb wireless-tools rfkill iproute2 ethtool dnsmasq \
  aircrack-ng hcxtools hcxdumptool mdk4 reaver bully bettercap nmap macchanger \
  tshark tcpdump tcpreplay python3-scapy 2>/dev/null'
wifi_stop
