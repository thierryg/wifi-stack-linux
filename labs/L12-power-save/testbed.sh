#!/bin/sh
# testbed.sh - simulated fallback of L12: an AP in namespace "ap", a station.
#
# The buffering, the TIM, and the DTIM timing come from the real mac80211 and
# from real beacon intervals. The radio is simulated: nothing sleeps, nothing
# draws current, so no power figure can come from here.
#
# The network is open on purpose. mac80211_hwsim (Linux 7.3) sends the group
# frames buffered for DTIM from its beacon timer, without the encryption step
# of its normal transmit path, so the station of a protected network drops them.
# Sourced by run.sh after labs/common/env.sh (HWSIM_ARGS="radios=2").
# SPDX-License-Identifier: BSD-3-Clause
lab_ns ap phy0
ip addr add 10.12.0.2/24 dev wlan1

# l12_ap DTIM: (re)start the AP with this DTIM period and wait for the station
l12_ap() {
    wpa_cli -i wlan1 terminate >/dev/null 2>&1 || true
    if [ -e /run/l12-ap.pid ]; then
        kill "$(cat /run/l12-ap.pid)"; lab_wait 5 sh -c '[ ! -e /run/l12-ap.pid ]'
    fi
    lab_wait 5 sh -c '! pgrep -x wpa_supplicant'
    cat > "$OUT/hostapd.conf" <<EOF
interface=wlan0
driver=nl80211
ctrl_interface=/run/hostapd
ssid=lab-ps
hw_mode=g
channel=6
ieee80211n=1
wmm_enabled=1
beacon_int=100
dtim_period=$1
EOF
    cat > "$OUT/sta.conf" <<'EOF'
ctrl_interface=/run/wpa_supplicant
network={
    ssid="lab-ps"
    key_mgmt=NONE
}
EOF
    ip netns exec ap hostapd -B -P /run/l12-ap.pid "$OUT/hostapd.conf" >/dev/null
    ip netns exec ap ip addr replace 10.12.0.1/24 dev wlan0
    wpa_supplicant -B -i wlan1 -c "$OUT/sta.conf" >/dev/null
    lab_wait 20 sh -c "wpa_cli -i wlan1 status | grep -q wpa_state=COMPLETED"
    ping -c 2 -i 0.2 -q 10.12.0.1 >/dev/null
}

# l12_delay SOURCE KIND POWER_SAVE DTIM: send 20 datagrams from the AP to the
# station (KIND is unicast or broadcast) and add a line to $OUT/dtim.tsv
l12_delay() {
    [ -s "$OUT/dtim.tsv" ] ||
        printf 'source\tkind\tpower_save\tdtim\tframes\tmedian_ms\tmax_ms\n' > "$OUT/dtim.tsv"
    case $2 in unicast) to=10.12.0.2 ;; *) to=10.12.0.255 ;; esac
    raw=$OUT/delay-$2-$3-$4.txt
    python3 "$LAB/oneway.py" recv 5012 20 "$raw" & rx=$!
    ip netns exec ap python3 "$LAB/oneway.py" send "$to" 5012 20
    wait "$rx"
    sort -n "$raw" | awk -v s="$1" -v k="$2" -v p="$3" -v d="$4" '{ t[NR] = $1 }
        END { printf "%s\t%s\t%s\t%s\t%d\t%s\t%s\n", s, k, p, d, NR, t[int((NR + 1) / 2)], t[NR] }' \
        >> "$OUT/dtim.tsv"
    tail -1 "$OUT/dtim.tsv"
}
