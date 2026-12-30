#!/bin/sh
# map.sh - one line per radio: phy, interfaces, driver, bus, firmware, MLME
# location, and controlling daemon.
# SPDX-License-Identifier: BSD-3-Clause
printf 'phy\tinterface\tdriver\tbus\tfirmware\tmlme\tdaemon\n'
for phy in /sys/class/ieee80211/*; do
    name=${phy##*/}
    driver=todo     # TODO 1: the parent device links to its driver
    bus=todo        # TODO 2: and to its bus or class
    mlme=todo       # TODO 3: mac80211 or firmware? Look at debugfs
    for net in "$phy"/device/net/*; do
        [ -e "$net" ] || continue
        ifname=${net##*/}
        fw=todo     # TODO 4: ethtool -i
        daemon=todo # TODO 5: which daemon answers for this interface?
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$name" "$ifname" "$driver" "$bus" \
            "$fw" "$mlme" "$daemon"
    done
done
