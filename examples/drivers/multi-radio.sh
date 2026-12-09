#!/bin/sh
# multi-radio.sh - create several virtual radios with mac80211_hwsim and list
# them. Demonstrates the radios= parameter and per-phy netdevs. Needs root.
set -eu

N="${1:-4}"

echo "## (re)load mac80211_hwsim with radios=$N"
rmmod mac80211_hwsim 2>/dev/null || true
modprobe mac80211_hwsim radios="$N"

echo
echo "## phys now present"
ls -1 /sys/class/ieee80211/

echo
echo "## phy -> netdev -> permanent MAC"
for phy in /sys/class/ieee80211/*; do
    p=$(basename "$phy")
    for nd in "$phy"/device/net/*; do
        [ -e "$nd" ] || continue
        dev=$(basename "$nd")
        mac=$(cat "$nd/address" 2>/dev/null)
        printf '%-6s %-8s %s\n' "$p" "$dev" "$mac"
    done
done

echo
echo "## iw dev summary"
iw dev | awk '/phy#|Interface|addr|type/'
