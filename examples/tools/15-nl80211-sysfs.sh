#!/bin/sh
# 15-nl80211-sysfs.sh - the interfaces beneath the tools: nl80211 by hand
# (every iw command is a generic-netlink message to the nl80211 family), and
# the sysfs/debugfs views mac80211 exports (cross-ref the config chapter).
# SPDX-License-Identifier: BSD-3-Clause
WIFI_RADIOS=2 . lab/wifi-env.sh

echo "### nl80211 is a generic-netlink family; iw resolves it by name"
runs 'iw --version'
runs 'genl-ctrl-list 2>/dev/null | grep -i nl80211 || echo "(genl-ctrl-list not installed; nl80211 id is resolved by iw via CTRL_CMD_GETFAMILY)"'
echo "# 'iw dev' == NL80211_CMD_GET_INTERFACE dump; add --debug to see the raw msg"
runs 'iw dev wlan0 info'

echo
echo "### sysfs: the cfg80211/mac80211 object tree"
runs 'ls /sys/class/ieee80211/'
runs 'cat /sys/class/ieee80211/phy0/index'
runs 'cat /sys/class/ieee80211/phy0/macaddress'
runs 'ls /sys/class/net/wlan0/'
runs 'cat /sys/class/net/wlan0/address'
runs 'cat /sys/class/net/wlan0/type'

echo
echo "### debugfs: mac80211/cfg80211 internal state"
runs 'ls /sys/kernel/debug/ieee80211/phy0/ 2>/dev/null | head'
runs 'cat /sys/kernel/debug/ieee80211/phy0/hwflags 2>/dev/null | head'
runs 'ls /sys/kernel/debug/ieee80211/phy0/netdev:wlan0/ 2>/dev/null | head'

echo
echo "### module view"
runs 'lsmod | grep -E "mac80211|cfg80211|hwsim"'
runs 'modinfo mac80211_hwsim | grep -E "^filename|^description|^parm:" | head'
wifi_stop
