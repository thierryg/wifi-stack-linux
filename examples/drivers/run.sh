#!/bin/sh
# run.sh - driver-layer captures for Chapter 11, run inside the lab VM.
#
#   lab/vm.sh "sh /work/examples/drivers/run.sh"
#
# Sources lab/wifi-env.sh (virtual radios via mac80211_hwsim), then writes
# results/drivers-*.txt with the real output of each probe. Everything here is
# the lab's one driver, mac80211_hwsim; real-hardware drivers are described from
# source in the chapter and are "not in the lab".
# SPDX-License-Identifier: BSD-3-Clause
set -u

WIFI_RADIOS=${WIFI_RADIOS:-4}
export WIFI_RADIOS
# shellcheck disable=SC1091
. /work/lab/wifi-env.sh

mkdir -p /work/results
cd /work || exit 1
PHY=$(set -- $PHYS; echo "$1")
IF=$(set -- $IFACES; echo "$1")

# 1. the module and its parameters ------------------------------------------
{
    run modinfo mac80211_hwsim
    echo
    echo "# parameters only:"
    run modinfo -F parm mac80211_hwsim
    echo
    run sh -c 'lsmod | grep -E "mac80211|cfg80211|hwsim"'
} > results/drivers-modinfo.txt 2>&1

# 2. phy capabilities as iw sees them ---------------------------------------
{
    echo "# phy = $PHY"
    run iw phy "$PHY" info
} > results/drivers-iwlist.txt 2>&1

# 3. driver binding: ethtool -i and the sysfs driver link -------------------
{
    run ethtool -i "$IF"
    echo
    run sh -c "readlink -f /sys/class/net/$IF/device/driver"
    run sh -c "cat /sys/class/net/$IF/phy80211/name"
} > results/drivers-ethtool.txt 2>&1

# 4. the wiphy in sysfs -----------------------------------------------------
{
    run sh -c "ls -l /sys/class/ieee80211/$PHY/"
    echo
    for a in index macaddress address_mask name; do
        [ -r "/sys/class/ieee80211/$PHY/$a" ] &&
            printf '%-14s %s\n' "$a" "$(cat /sys/class/ieee80211/$PHY/$a)"
    done
    echo
    run sh -c "readlink -f /sys/class/ieee80211/$PHY/device || echo '(virtual)'"
} > results/drivers-sysfs.txt 2>&1

# 5. several radios at once -------------------------------------------------
{
    echo "# loaded with radios=$WIFI_RADIOS"
    run sh -c 'ls -1 /sys/class/ieee80211/'
    echo
    echo "# phy -> netdev -> MAC"
    for p in /sys/class/ieee80211/*; do
        for nd in "$p"/device/net/*; do
            [ -e "$nd" ] || continue
            printf '%-6s %-8s %s\n' "${p##*/}" "${nd##*/}" \
                "$(cat "$nd/address")"
        done
    done
    echo
    run iw dev
} > results/drivers-multiradio.txt 2>&1

# 6. the driver's debugfs ---------------------------------------------------
{
    run sh -c "ls /sys/kernel/debug/ieee80211/$PHY/ 2>/dev/null"
    echo
    run sh -c "cat /sys/kernel/debug/ieee80211/$PHY/hwflags 2>/dev/null"
} > results/drivers-debugfs.txt 2>&1

# 7. a realistic medium with wmediumd (if the binary is present) ------------
{
    if command -v wmediumd >/dev/null 2>&1; then
        sh /work/examples/drivers/wmediumd-demo.sh
    else
        echo "wmediumd not installed in the lab image - medium is ideal"
        echo "(hwsim delivers every frame to every radio on the channel)"
    fi
} > results/drivers-wmediumd.txt 2>&1

wifi_stop 2>/dev/null || true
echo "drivers: wrote results/drivers-*.txt"
ls -1 results/drivers-*.txt
