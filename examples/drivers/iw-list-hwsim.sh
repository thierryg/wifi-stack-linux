#!/bin/sh
# iw-list-hwsim.sh - capabilities of a mac80211_hwsim phy as iw sees them.
# Loads the module with one radio if no phy exists yet. Read-only otherwise.
set -eu

modprobe mac80211_hwsim radios=1 2>/dev/null || true

phy=$(ls /sys/class/ieee80211/ 2>/dev/null | head -n1)
if [ -z "${phy:-}" ]; then
    echo "no ieee80211 phy present" >&2
    exit 1
fi
echo "## phy = $phy"

echo
echo "## supported interface modes"
iw phy "$phy" info | sed -n '/Supported interface modes/,/^\t[A-Za-z]/p' |
    grep -E '\* ' || true

echo
echo "## bands, channels and HT/VHT/HE/EHT capability lines"
iw phy "$phy" info |
    grep -E 'Band [0-9]|Capabilities:|HE |EHT |VHT |Frequencies:|MHz \[' |
    head -n 60

echo
echo "## software/device limits (combinations)"
iw phy "$phy" info | sed -n '/valid interface combinations/,/HT Capability/p' |
    head -n 20
