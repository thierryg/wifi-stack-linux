#!/bin/sh
# 60-rfkill-reg.sh - rfkill (soft/hard radio blocks via /dev/rfkill) and the
# regulatory subsystem (in-kernel regdb loaded from the signed
# /lib/firmware/regulatory.db; crda has been obsolete since Linux 4.15).
# SPDX-License-Identifier: BSD-3-Clause
WIFI_RADIOS=2 . lab/wifi-env.sh

echo "### rfkill: list, block, unblock"
run rfkill list
run rfkill --version
run rfkill block wlan
run rfkill list wifi
runs 'ls -l /dev/rfkill'
run rfkill unblock wlan
run rfkill list wifi

echo
echo "### the regulatory domain (hwsim starts in the world domain '00')"
run iw reg get
echo "--- set a country, re-read: the kernel applies the regdb rules ---"
run iw reg set US
sleep 2
runs 'iw reg get | sed -n "1,14p"'
run iw reg set DE
sleep 2
runs 'iw reg get | sed -n "1,12p"'

echo
echo "### the signed database that the kernel loads"
runs 'ls -l /lib/firmware/regulatory.db*'
# shellcheck disable=SC2016
runs 'dpkg-query -W -f "\${Package} \${Version}\n" wireless-regdb'
runs 'dmesg | grep -i "regulatory\|cfg80211" | tail -6'

echo
echo "### per-channel 5 GHz limits the regdb imposes (after US)"
run iw reg set US
sleep 2
runs 'iw phy phy0 info | sed -n "/5180.0 MHz/,/5260.0 MHz/p" | head -16'
wifi_stop
