#!/bin/sh
# ethtool-driver.sh - driver binding and version for a wlan interface.
# In the lab the bound driver is mac80211_hwsim; on real hardware it is the
# vendor driver (iwlwifi, ath9k, mt76...). Read-only.
set -eu

dev="${1:-}"
if [ -z "$dev" ]; then
    dev=$(ls /sys/class/net | while read -r n; do
        [ -d "/sys/class/net/$n/phy80211" ] && { echo "$n"; break; }
    done)
fi
[ -n "${dev:-}" ] || { echo "no wireless netdev found" >&2; exit 1; }
echo "## interface = $dev"

echo
echo "## ethtool -i (driver, version, firmware, bus)"
ethtool -i "$dev" 2>/dev/null || echo "ethtool not available"

echo
echo "## driver symlink under sysfs"
readlink -f "/sys/class/net/$dev/device/driver" 2>/dev/null || true

echo
echo "## which phy this netdev belongs to"
cat "/sys/class/net/$dev/phy80211/name" 2>/dev/null || true
