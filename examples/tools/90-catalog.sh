#!/bin/sh
# 90-catalog.sh - the security/offensive and WIDS tool catalogue (cross-ref the
# attacks chapter): identity and version of each tool only. These are for
# networks you own or are authorized to test; nothing here is pointed at a real
# network. mac80211_hwsim's shared medium does carry injected frames, so these
# tools run, but there is no real RF.
# SPDX-License-Identifier: BSD-3-Clause
WIFI_RADIOS=1 . lab/wifi-env.sh

echo "### aircrack-ng suite"
runs 'aircrack-ng --help 2>&1 | sed -n "1,4p"'
runs 'airmon-ng --help 2>&1 | sed -n "1,6p"'
runs 'airodump-ng --help 2>&1 | sed -n "1,6p"'
runs 'aireplay-ng --help 2>&1 | sed -n "1,8p"'

echo
echo "### PMKID/handshake capture and conversion"
runs 'hcxdumptool --version 2>&1 | head -2'
runs 'hcxpcapngtool --version 2>&1 | head -2'

echo
echo "### WIDS / recon / injection frameworks"
runs 'mdk4 --help 2>&1 | sed -n "1,10p"'
runs 'reaver 2>&1 | sed -n "1,6p"'
runs 'wash 2>&1 | sed -n "1,4p"'
# shellcheck disable=SC2016
runs 'dpkg-query -W -f "bettercap \${Version}\n" bettercap'
runs 'bully 2>&1 | sed -n "1,5p"'

echo
echo "### helpers"
runs 'macchanger --version 2>&1 | head -1'
runs 'nmap --version 2>&1 | head -2'

echo
echo "### Scapy 802.11 layer (Python) is importable"
runs 'python3 -c "from scapy.layers.dot11 import Dot11, Dot11Beacon, RadioTap; print(\"scapy dot11 OK:\", Dot11, Dot11Beacon)"'

echo
echo "### not packaged in Debian trixie (documented, not installed):"
echo "#   kismet (own apt repo), crda/regdbdump (obsolete since 4.15),"
echo "#   hostapd-mana / hostapd-wpe / eaphammer / wifiphisher (build from source)"
for t in kismet crda regdbdump hostapd-mana eaphammer wifiphisher; do
    printf '%-14s %s\n' "$t" "$(command -v "$t" 2>/dev/null || echo 'not installed')"
done
wifi_stop
