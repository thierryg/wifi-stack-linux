#!/bin/sh
# SPDX-License-Identifier: BSD-3-Clause
PATH=/opt/venv/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin
. labs/common/check-lib.sh
tree=$OUT/tree.txt

# under PARENT CHILD: a line that matches CHILD appears below PARENT, before
# the next line with PARENT's indentation or less
under() {
    awk -v p="$1" -v c="$2" '
        { match($0, /^ */); ind = RLENGTH }
        inside && ind <= depth { inside = 0 }
        inside && $0 ~ c { ok = 1 }
        $0 ~ p { inside = 1; depth = ind }
        END { exit !ok }' "$tree"
}
same_stations() {
    iw_n=$(grep -c '^Station' "$OUT/iw-stations.txt")
    [ "$iw_n" -gt 0 ] || return 1
    [ "$(grep -cE '^ +sta ([0-9a-f]{2}:){5}[0-9a-f]{2} ' "$tree")" -eq "$iw_n" ] || return 1
    for m in $(awk '/^Station/ { print $2 }' "$OUT/iw-stations.txt"); do grep -q "sta $m " "$tree" || return 1; done
}
criterion "three wiphys are listed" sh -c '[ "$(grep -c "^phy[0-9]* struct wiphy" "$0")" -eq 3 ]' "$tree"
criterion "phy0 owns wlan0, an AP" under '^phy0 ' ' wlan0 .*type=AP( |$)'
criterion "phy1 owns wlan1, a station" under '^phy1 ' ' wlan1 .*type=STATION( |$)'
criterion "wlan0 knows the station on wlan1" under ' wlan0 ' "sta $(cat /sys/class/net/wlan1/address) "
criterion "wlan0 knows the station on wlan2" under ' wlan0 ' "sta $(cat /sys/class/net/wlan2/address) "
criterion "wlan1 has one peer: the AP" under ' wlan1 ' "sta $(cat /sys/class/net/wlan0/address) "
criterion "every station is AUTHORIZED with a CCMP key" \
    sh -c 'n=$(grep -c "^ *sta " "$0"); [ "$n" -gt 0 ] && [ "$(grep -c "state=AUTHORIZED ptk=CCMP" "$0")" -eq "$n" ]' "$tree"
criterion "the stations are the same as in iw station dump" same_stations
verdict
