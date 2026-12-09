#!/bin/sh
# wifi-sysfs-audit.sh - enumerate the kernel-exposed Wi-Fi interfaces
# (procfs, sysfs, debugfs) for every wiphy and Wi-Fi netdev on the system.
# Read-only: it cats and lists, it never writes. Safe on a real host.
#
#   sh wifi-sysfs-audit.sh [PHY] [IFACE]
#
# With no arguments it discovers every phy under /sys/class/ieee80211 and every
# interface with a phy80211 link. Entries that need root are printed with a
# note when unreadable. See Chapter 12 for what each entry means.
# SPDX-License-Identifier: BSD-3-Clause
# shellcheck disable=SC2012  # plain `ls` of sysfs/debugfs dirs is intentional
set -u

# show FILE: print "path = value" for a one-line sysfs/proc file, or a note.
show() {
    if [ -r "$1" ]; then
        _v=$(tr '\n' ' ' < "$1" 2>/dev/null | sed 's/[[:space:]]*$//')
        printf '  %-52s = %s\n' "$1" "$_v"
    else
        printf '  %-52s = (unreadable; need root?)\n' "$1"
    fi
}

sec() { printf '\n== %s\n' "$*"; }

PHYS=${1:-$(ls /sys/class/ieee80211 2>/dev/null)}
[ -n "$PHYS" ] || { echo "no Wi-Fi phy found under /sys/class/ieee80211"; exit 0; }

sec "procfs: /proc/net/wireless (per-interface link stats)"
if [ -r /proc/net/wireless ]; then
    cat /proc/net/wireless
else
    echo "  /proc/net/wireless absent (no wireless interface up)"
fi

sec "procfs: Wi-Fi modules and interrupts"
grep -E 'cfg80211|mac80211|hwsim|iwlwifi|ath[0-9]|mt76|rtw' /proc/modules 2>/dev/null \
    || echo "  (no matching module in /proc/modules)"
grep -iE 'iwlwifi|ath|mt76|rtw|hwsim|wifi|wlan' /proc/interrupts 2>/dev/null \
    || echo "  (no Wi-Fi IRQ line; virtual radios have no device interrupt)"

sec "procfs: /proc/crypto ciphers used by the data path (cross-ref Ch.9)"
grep -iE 'ccm|gcm|aes|^name' /proc/crypto 2>/dev/null \
    | grep -iE 'ccm|gcm|aes' | sort -u | head -n 20 \
    || echo "  (none registered yet)"

for phy in $PHYS; do
    base=/sys/class/ieee80211/$phy
    [ -d "$base" ] || continue
    sec "sysfs wiphy: $base"
    for a in index name macaddress address_mask addresses; do
        [ -e "$base/$a" ] && show "$base/$a"
    done
    printf '  %-52s -> %s\n' "$base/device" \
        "$(readlink -f "$base/device" 2>/dev/null || echo '(virtual)')"

    # every netdev under this wiphy
    for nd in "$base"/device/net/*; do
        [ -e "$nd" ] || continue
        ifc=${nd##*/}
        sec "sysfs netdev: /sys/class/net/$ifc"
        for a in address addr_len type flags operstate mtu; do
            [ -e "/sys/class/net/$ifc/$a" ] && show "/sys/class/net/$ifc/$a"
        done
        printf '  %-52s -> %s\n' "/sys/class/net/$ifc/phy80211" \
            "$(readlink "/sys/class/net/$ifc/phy80211" 2>/dev/null)"
        # runtime power management
        for a in control runtime_status; do
            [ -e "/sys/class/net/$ifc/device/power/$a" ] &&
                show "/sys/class/net/$ifc/device/power/$a"
        done
    done

    sec "sysfs rfkill for $phy"
    for rk in "$base"/rfkill*; do
        [ -d "$rk" ] || continue
        for a in name type state soft hard; do
            [ -e "$rk/$a" ] && show "$rk/$a"
        done
    done

    sec "debugfs: /sys/kernel/debug/ieee80211/$phy (needs root + debugfs)"
    dbg=/sys/kernel/debug/ieee80211/$phy
    if [ -d "$dbg" ]; then
        ls -1 "$dbg" 2>/dev/null | sed 's/^/  /'
        if [ -r "$dbg/hwflags" ]; then
            echo "  --- hwflags:"; sed 's/^/    /' "$dbg/hwflags"
        fi
        for nd in "$dbg"/netdev:*; do
            [ -d "$nd" ] || continue
            echo "  --- ${nd##*/} (per-interface):"
            ls -1 "$nd" 2>/dev/null | sed 's/^/    /'
            for st in "$nd"/stations/*; do
                [ -d "$st" ] || continue
                echo "    station ${st##*/}: (per-station counters; keys dir"
                echo "      lists key slots by index, NOT key material)"
                ls -1 "$st" 2>/dev/null | tr '\n' ' ' | sed 's/^/      /'
                echo
                break
            done
        done
    else
        echo "  (debugfs not mounted, or CONFIG_MAC80211_DEBUGFS off)"
    fi
done

sec "sysfs module parameters"
for m in mac80211_hwsim cfg80211 mac80211; do
    pdir=/sys/module/$m/parameters
    [ -d "$pdir" ] || continue
    echo "  $m:"
    for p in "$pdir"/*; do
        [ -e "$p" ] || continue
        show "$p"
    done
done

echo
echo "wifi-sysfs-audit: done."
