#!/bin/sh
# map.sh - one line per radio: phy, interfaces, driver, bus, firmware, MLME
# location, and controlling daemon. Works on a lab VM and on a real machine.
# SPDX-License-Identifier: BSD-3-Clause

# daemon IFACE: who answers on the interface's control socket?
daemon() {
    if [ "$(hostapd_cli -i "$1" ping 2>/dev/null)" = PONG ]; then echo hostapd
    elif [ "$(wpa_cli -i "$1" ping 2>/dev/null)" = PONG ]; then echo wpa_supplicant
    elif busctl --system status net.connman.iwd >/dev/null 2>&1; then echo iwd
    else echo none; fi
}

printf 'phy\tinterface\tdriver\tbus\tfirmware\tmlme\tdaemon\n'
for phy in /sys/class/ieee80211/*; do
    name=${phy##*/}
    # The parent device links to its driver and to its bus (or class)
    driver=$(basename "$(readlink -f "$phy/device/driver")")
    bus=$(basename "$(readlink -f "$phy/device/subsystem")")
    # mac80211 creates hwflags in debugfs; a FullMAC driver has no such file
    if [ -e "/sys/kernel/debug/ieee80211/$name/hwflags" ]; then mlme=mac80211
    else mlme=firmware; fi
    for net in "$phy"/device/net/*; do
        [ -e "$net" ] || continue
        # A phy's parent may own several radios: keep this phy's interfaces
        [ "$(cat "$net/phy80211/name")" = "$name" ] || continue
        ifname=${net##*/}
        fw=$(ethtool -i "$ifname" 2>/dev/null | sed -n 's/^firmware-version: //p')
        case $fw in ''|N/A) fw=none ;; esac
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$name" "$ifname" "$driver" "$bus" \
            "$fw" "$mlme" "$(daemon "$ifname")"
    done
done
