#!/bin/sh
# stack-nl80211.sh - the nl80211 generic-netlink control plane: the family, its
# multicast groups, the commands and features the stack advertises, and the WEXT
# compat shim. Runs inside the lab VM.
#   lab/vm.sh "sh examples/stack/stack-nl80211.sh" > results/stack-nl80211.txt
# SPDX-License-Identifier: BSD-3-Clause
set -u
# shellcheck source=/dev/null
. lab/wifi-env.sh

echo "## the nl80211 generic-netlink family and its multicast groups"
if command -v genl >/dev/null 2>&1; then
    # Print the nl80211 family block (Name:..next Name:), then its header line
    # and the multicast-group names within it.
    runs "genl ctrl list | awk '/^Name: nl80211/{p=1} p&&/^Name: MAC80211/{exit} \
p' | awk '/^Name:|ID:/{print} /multicast groups:/{m=1;print;next} \
m&&/name:/{print} m&&/^Name:/{m=0}'"
else
    echo "(no genl tool in image; iw below proves nl80211 is live)"
fi

echo; echo "## nl80211 commands the driver/stack supports (iw phy info)"
runs "iw phy0 info | sed -n '/Supported commands/,/support/p' | head -70"

echo; echo "## wiphy software/extended features"
runs "iw phy0 info | grep -E 'Supported extended feature|^\\s+\\* ' \
| grep -iE 'feature|RANDOM|SAE|FILS|SCAN|OWE|FTM|DFS|offload' | head -40"
runs "iw list | sed -n '/Supported interface modes/,/Band 1/p'"

echo; echo "## events over nl80211 multicast (scan + mlme) during a scan"
runs "( iw event -t & ) ; sleep 1 ; iw dev wlan1 scan >/dev/null 2>&1 ; \
sleep 2 ; pkill -x iw"

echo; echo "## WEXT compat shim (present only with CONFIG_CFG80211_WEXT)"
runs "cat /proc/net/wireless 2>/dev/null || echo '(no /proc/net/wireless)'"
runs "iwconfig 2>/dev/null | head -20 || echo '(no iwconfig)'"
