#!/bin/sh
# sysfs-phy.sh - walk /sys/class/ieee80211/phyN/ for one phy.
# Shows the attributes cfg80211 exports per wiphy. Read-only.
set -eu

phy="${1:-$(ls /sys/class/ieee80211/ 2>/dev/null | head -n1)}"
base="/sys/class/ieee80211/$phy"
[ -d "$base" ] || { echo "no such phy: $phy" >&2; exit 1; }
echo "## phy = $phy  ($base)"

echo
echo "## scalar attributes"
for a in index macaddress address_mask name; do
    [ -r "$base/$a" ] && printf '%-14s %s\n' "$a" "$(cat "$base/$a")"
done

echo
echo "## device link (bus/driver behind this wiphy)"
readlink -f "$base/device" 2>/dev/null || echo "(virtual - no bus device)"
readlink -f "$base/device/driver" 2>/dev/null || true

echo
echo "## child net interfaces / virtual interfaces"
ls -1 "$base/device/net" 2>/dev/null || true
for d in "$base"/../../ieee80211/"$phy"/device/net/*; do
    [ -e "$d" ] && echo "  netdev: $(basename "$d")"
done 2>/dev/null || true

echo
echo "## rfkill state for this phy"
for rk in "$base"/rfkill*/; do
    [ -d "$rk" ] || continue
    printf 'rfkill %s: soft=%s hard=%s\n' "$(basename "$rk")" \
        "$(cat "$rk/soft" 2>/dev/null)" "$(cat "$rk/hard" 2>/dev/null)"
done
