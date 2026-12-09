#!/bin/sh
# stack-introspect.sh - read-only tour of the Linux wireless stack device model.
# Runs inside the lab VM; sources lab/wifi-env.sh for setup and the run/runs
# helpers. Collect with:
#   lab/vm.sh "sh examples/stack/stack-introspect.sh" > results/stack-introspect.txt
# SPDX-License-Identifier: BSD-3-Clause
set -u
# shellcheck source=/dev/null
. lab/wifi-env.sh

echo "PHYS=$PHYS"
echo "IFACES=$IFACES"

echo; echo "## loaded modules and the core versions"
runs "lsmod | awk 'NR==1 || /cfg80211|mac80211|hwsim/'"
runs "modinfo cfg80211 | grep -E '^(filename|version|license|author|depends|description)'"
runs "modinfo mac80211 | grep -E '^(filename|version|license|depends|description)'"
runs "modinfo mac80211_hwsim | grep -E '^(filename|version|license|parm):'"

echo; echo "## /sys/class/ieee80211 - the wiphy device model"
run ls -l /sys/class/ieee80211/
for p in $PHYS; do
    runs "ls /sys/class/ieee80211/$p"
    runs "cat /sys/class/ieee80211/$p/index /sys/class/ieee80211/$p/macaddress"
done

echo; echo "## netdevs bound to a wiphy (/sys/class/net/<if>/phy80211)"
for i in $IFACES; do
    runs "echo $i type=\$(cat /sys/class/net/$i/type) \
phy=\$(basename \$(readlink /sys/class/net/$i/phy80211))"
done

echo; echo "## debugfs: /sys/kernel/debug/ieee80211 tree"
runs "find /sys/kernel/debug/ieee80211 -maxdepth 3 | sort | head -120"

echo; echo "## iw list - full capabilities of phy0"
run iw phy0 info

echo; echo "## iw dev - interfaces and their modes"
run iw dev
