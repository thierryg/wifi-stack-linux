#!/bin/sh
# scenario.sh - one hidden bottleneck at a time, for lab L21 (VM fallback).
#
#   scenario.sh start A|B|C|D    prepare the network with one bottleneck
#   scenario.sh measure KNOB     run iperf3 for $SECONDS_PER_RUN s, print Mbit/s
#   scenario.sh stop
#
# The station (wlan0, 10.21.0.2) sends TCP to the access point (phy1 in the
# namespace "l21ap", 10.21.0.1). KNOB changes one resource and nothing else:
#   base      the path as it is
#   cpu       one core only (the rest offline), loaded with two busy loops
#   air       the station may only use the 6 Mbit/s rate
#   bus       half the bus capacity (a netem rate stands in for SDIO or USB)
#   window    four TCP connections, hence four times the data in flight
# On hardware, replace this file with your own knobs: see README.md, part B.
# SPDX-License-Identifier: BSD-3-Clause
: "${LAB:?set by labs/common/lab-run.sh}" "${OUT:?set by labs/common/lab-run.sh}"
# shellcheck source=labs/common/env.sh
. labs/common/env.sh
S=/tmp/wifi/l21
T=${SECONDS_PER_RUN:-6}
mkdir -p "$S"

# online_cpus STATE: set every hot-pluggable CPU (all but cpu0) online (1) or
# offline (0). The cpu knob squeezes the processor this way; see measure().
online_cpus() {
    for c in /sys/devices/system/cpu/cpu[1-9]*/online; do echo "$1" > "$c" 2>/dev/null; done
}

# shape BUS_MBIT DELAY_MS: capacity of the stand-in bus, and the path delay
shape() {
    tc qdisc replace dev wlan0 root netem limit 2000 rate "$1mbit" ${2:+delay "$2ms"}
}

start_scenario() {
    BUS=1000 DELAY="" RATE="" WINDOW=""
    case $1 in
        A) RATE=24 ;;
        B) BUS=6 ;;
        C) DELAY=60 WINDOW=32K ;;
        D) ;;
        *) echo "usage: scenario.sh start A|B|C|D" >&2; exit 2 ;;
    esac
    stop_scenario
    printf 'BUS=%s DELAY=%s RATE=%s WINDOW=%s\n' "$BUS" "$DELAY" "$RATE" "$WINDOW" > "$S/state"
    iw reg set FR; sleep 1
    [ -e /run/netns/l21ap ] || lab_ns l21ap phy1
    if [ -n "$RATE" ]; then
        # wmediumd spends the airtime that each frame needs at its rate. It runs
        # real-time (chrt), so the cpu knob's busy loops cannot starve the airtime
        # engine: scenario A stays limited by the air, not by the simulator's own
        # CPU cost. The CPU-bound scenario D has no wmediumd, so the knob still
        # throttles its kernel receive path and the CPU shows as its bottleneck.
        echo 'ifaces: { ids = [ "42:00:00:00:00:00", "42:00:00:00:01:00", "42:00:00:00:02:00" ]; };' > "$S/medium.cfg"
        chrt -r 50 wmediumd -c "$S/medium.cfg" > "$S/medium.log" 2>&1 &
        echo $! > "$S/medium.pid"
        # wmediumd always knows the 42:... address of a radio. It forgets the usual
        # 02:... one after each scan (mac80211_hwsim_sw_scan_complete()).
        sleep 1
        ip link set wlan0 down address 42:00:00:00:00:00
        ip -n l21ap link set wlan1 down address 42:00:00:00:01:00
    fi
    # 5 GHz without HT: wmediumd only knows the 802.11a rates
    printf '%s\n' interface=wlan1 driver=nl80211 ctrl_interface=/run/hostapd ssid=l21 \
        hw_mode=a channel=36 country_code=FR > "$S/ap.conf"
    ip netns exec l21ap hostapd -B -P "$S/ap.pid" "$S/ap.conf" > "$S/ap.log"
    lab_wait 20 ip netns exec l21ap sh -c 'hostapd_cli -i wlan1 status | grep -q state=ENABLED'
    ip -n l21ap addr replace 10.21.0.1/24 dev wlan1
    ip link set wlan0 up
    iw dev wlan0 connect -w l21 5180 > "$S/connect.log" || iw dev wlan0 connect -w l21 5180
    ip addr replace 10.21.0.2/24 dev wlan0
    # shellcheck disable=SC2086
    [ -z "$RATE" ] || iw dev wlan0 set bitrates legacy-5 $RATE
    shape "$BUS" "$DELAY"
    ip netns exec l21ap iperf3 -s -D -I "$S/iperf.pid" >/dev/null
    lab_wait 10 ping -c 1 -W 1 10.21.0.1
}

measure() {
    # shellcheck source=/dev/null
    . "$S/state"
    streams=1
    case $1 in
        base) ;;
        # Squeeze the processor: leave one core online and load it with two busy
        # loops. hwsim's forwarding is one RX softirq, so on a free second core it
        # is never CPU-bound; one core shared with two loops is. Only the scenario
        # that is really CPU-bound (D, free-running at the hardware's full rate)
        # then loses a clear slice of throughput. A near-idle flow (A/B/C) sleeps
        # ~95% of the time waiting on the air or the bus, so CFS sleeper fairness
        # still hands it the core the instant a frame arrives: it is barely
        # touched, and its own bottleneck (air/bus/window) still dominates.
        # Offline alone drops D only ~20% (one core is enough for the softirq);
        # the two loops on that one core are what make the CPU the bottleneck.
        cpu)
            online_cpus 0
            : > "$S/burn.pids"
            for _ in 1 2; do sh -c 'while :; do :; done' & echo $! >> "$S/burn.pids"; done ;;
        air) iw dev wlan0 set bitrates legacy-5 6 ;;
        bus) shape $((BUS / 2)) "$DELAY" ;;
        window) streams=4 ;;
        *) echo "unknown knob: $1" >&2; exit 2 ;;
    esac
    timeout $((T + 20)) iperf3 -c 10.21.0.1 -t "$T" -O 1 -P "$streams" ${WINDOW:+-w "$WINDOW"} -J > "$S/iperf.json"
    jq -r '(.end.sum_received.bits_per_second // 0) / 1e6 * 100 | round / 100' "$S/iperf.json"
    # stop the busy loops and bring every core back online
    [ "$1" != cpu ] || { while read -r p; do kill "$p" 2>/dev/null; done < "$S/burn.pids"; rm -f "$S/burn.pids"; online_cpus 1; }
    # shellcheck disable=SC2086
    [ "$1" != air ] || iw dev wlan0 set bitrates ${RATE:+legacy-5 $RATE}
    [ "$1" != bus ] || shape "$BUS" "$DELAY"
}

stop_scenario() {
    # belt and suspenders: never let a cpu-knob burst of busy loops leak, and
    # always leave every core online
    [ -f "$S/burn.pids" ] && { while read -r p; do kill "$p" 2>/dev/null; done < "$S/burn.pids"; rm -f "$S/burn.pids"; }
    online_cpus 1
    iw dev wlan0 disconnect 2>/dev/null
    tc qdisc del dev wlan0 root 2>/dev/null
    for p in iperf ap medium; do
        [ -f "$S/$p.pid" ] || continue
        pid=$(tr -d '\0' < "$S/$p.pid")
        kill "$pid" 2>/dev/null
        lab_wait 5 sh -c "! kill -0 $pid" 2>/dev/null
        rm -f "${S:?}/${p:?}.pid"
    done
    iw dev wlan0 set bitrates 2>/dev/null
}

case ${1:-} in
    start) start_scenario "${2:?which scenario?}" ;;
    measure) measure "${2:?which knob?}" ;;
    stop) stop_scenario ;;
    *) sed -n '2,17s/^# \{0,1\}//p' "$0"; exit 2 ;;
esac
