#!/bin/sh
# case.sh - prepare one faulty network for lab L20.
#
#   case.sh start N       fault N (1-6)
#   case.sh start LETTER  blind case A-F; `case.sh shuffle SEED` drew the order
#   case.sh symptom       what the user reports
#   case.sh stop          back to a clean state
#   case.sh shuffle SEED  draw a new order; the key goes to $OUT/key.tsv
#
# The access point is phy1 in the namespace "apns" (10.42.0.1); the station is
# wlan0 in the root namespace. Without a fault, `ping 10.42.0.1` works. State is
# in /tmp/wifi/l20: ap.conf, ap.log, sta.conf, sta.log. Do not read faults/.
# SPDX-License-Identifier: BSD-3-Clause
: "${LAB:?set by labs/common/lab-run.sh}" "${OUT:?set by labs/common/lab-run.sh}"
S=/tmp/wifi/l20

load_fault() {
    # Healthy defaults, which one fault file then breaks
    COUNTRY=FR CHANNEL=36 AP_PMF=1 STA_PMF=1 AP_PSK=correct-horse STA_PSK=correct-horse
    STA_ADDR=10.42.0.2/24 SNR=""
    before_station() { :; }
    after_station() { :; }
    # shellcheck source=/dev/null
    . "$LAB/faults/fault-$1.sh"
}

start_case() {
    case $1 in
        [1-6]) n=$1 ;;
        [A-F]) n=$(awk -v c="$1" '$1 == c { print $2 }' "$OUT/key.tsv") ;;
        *) echo "usage: case.sh start 1-6|A-F" >&2; exit 2 ;;
    esac
    stop_case
    load_fault "$n"
    echo "$n" > "$S/current"
    iw reg set "$COUNTRY"; sleep 1
    [ -e /run/netns/apns ] || lab_ns apns phy1
    # wmediumd only knows the 802.11a rates: hence 5 GHz, and no HT
    if [ -n "$SNR" ]; then
        cat > "$S/medium.cfg" <<EOF
ifaces: { ids = [ "42:00:00:00:00:00", "42:00:00:00:01:00", "42:00:00:00:02:00" ]; links = ( (0, 1, $SNR) ); };
EOF
        wmediumd -c "$S/medium.cfg" > "$S/medium.log" 2>&1 &
        echo $! > "$S/medium.pid"
        # wmediumd always knows the 42:... address of a radio. It forgets the usual
        # 02:... one after each scan (mac80211_hwsim_sw_scan_complete()).
        sleep 1
        ip link set wlan0 down address 42:00:00:00:00:00
        ip -n apns link set wlan1 down address 42:00:00:00:01:00
    fi
    cat > "$S/ap.conf" <<EOF
interface=wlan1
driver=nl80211
ctrl_interface=/run/hostapd
ssid=gateway
hw_mode=$([ "$CHANNEL" -gt 14 ] && echo a || echo g)
channel=$CHANNEL
wpa=2
wpa_key_mgmt=WPA-PSK WPA-PSK-SHA256
rsn_pairwise=CCMP
ieee80211w=$AP_PMF
wpa_passphrase=$AP_PSK
EOF
    cat > "$S/sta.conf" <<EOF
ctrl_interface=/run/wpa_supplicant
p2p_disabled=1
network={
    ssid="gateway"
    key_mgmt=WPA-PSK WPA-PSK-SHA256
    psk="$STA_PSK"
    ieee80211w=$STA_PMF
}
EOF
    ip netns exec apns hostapd -B -t -d -f "$S/ap.log" -P "$S/ap.pid" "$S/ap.conf" >/dev/null
    lab_wait 20 ip netns exec apns sh -c 'hostapd_cli -i wlan1 status | grep -q state=ENABLED'
    ip -n apns addr replace 10.42.0.1/24 dev wlan1
    before_station
    ip addr flush dev wlan0
    ip link set wlan0 up
    wpa_supplicant -B -t -d -f "$S/sta.log" -P "$S/sta.pid" -i wlan0 -c "$S/sta.conf" >/dev/null
    ip addr add "$STA_ADDR" dev wlan0
    after_station
    # Long enough for a healthy station to connect: what remains is the fault
    lab_wait "${SETTLE:-12}" sh -c 'wpa_cli -i wlan0 status | grep -q wpa_state=COMPLETED' 2>/dev/null
    sleep 1
}

stop_case() {
    for p in sta ap medium; do
        [ -f "$S/$p.pid" ] || continue
        pid=$(cat "$S/$p.pid")
        kill "$pid" 2>/dev/null
        lab_wait 5 sh -c "! kill -0 $pid" 2>/dev/null
        rm -f "${S:?}/${p:?}.pid"
    done
    rfkill unblock all
    rm -f "${S:?}/sta.log" "${S:?}/ap.log" "${S:?}/current"
}

if [ "${1:-}" = shuffle ]; then
    printf '%s\n' 1 2 3 4 5 6 | awk -v seed="${2:?SEED}" '
        BEGIN { srand(seed) } { a[NR] = $1 }
        END { for (i = 6; i > 1; i--) { j = int(rand() * i) + 1; t = a[i]; a[i] = a[j]; a[j] = t }
              for (i = 1; i <= 6; i++) printf "%c\t%s\n", 64 + i, a[i] }' > "$OUT/key.tsv"
    exit
fi
# shellcheck source=labs/common/env.sh
. labs/common/env.sh
mkdir -p "$S"
case ${1:-} in
    start) start_case "${2:?which case?}" ;;
    symptom)
        load_fault "$(cat "$S/current")"
        echo "Ticket: $TICKET"
        runs 'wpa_cli -i wlan0 status | grep -E "^(ssid|wpa_state|key_mgmt|ip_address)="'
        runs 'ping -c 10 -i 0.2 -W 1 10.42.0.1 | tail -3' ;;
    stop) stop_case ;;
    *) sed -n '2,14s/^# \{0,1\}//p' "$0"; exit 2 ;;
esac
