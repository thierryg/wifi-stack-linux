#!/bin/sh
# scenario.sh - build, load, exercise, and unload toysmac, inside the lab VM.
#
#   scenario.sh solution|start      results go to $OUT, for check.sh
#
# Each radio goes into its own network namespace. In one namespace, both
# addresses would be local and ping would use the loopback, not the driver.
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
variant=${1:?solution or start}

modprobe -r mac80211_hwsim
modprobe mac80211

"$LAB/build.sh" "$variant" >"$OUT/build.txt" 2>&1 || { cat "$OUT/build.txt"; exit 1; }
ko=/tmp/toy-build/1/toysmac.ko
conf=/tmp/toy; mkdir -p "$conf"
trace=/sys/kernel/tracing
mountpoint -q "$trace" || mount -t tracefs none "$trace"

cat >"$conf/hostapd.conf" <<EOF
interface=ap0
driver=nl80211
ctrl_interface=/run/hostapd
ssid=toy-net
hw_mode=g
channel=6
wpa=2
wpa_key_mgmt=WPA-PSK
rsn_pairwise=CCMP
ieee80211w=1
wpa_passphrase=labpass123
EOF
cat >"$conf/wpas.conf" <<EOF
ctrl_interface=/run/wpa_supplicant
network={
        ssid="toy-net"
        key_mgmt=WPA-PSK WPA-PSK-SHA256
        ieee80211w=2
        psk="labpass123"
}
EOF

ifname() { basename "$(echo /sys/class/ieee80211/"$1"/device/net/*)"; }
ap() { ip netns exec ap "$@"; }
sta() { ip netns exec sta "$@"; }
completed() { sta wpa_cli -i sta0 status | grep -q '^wpa_state=COMPLETED'; }

setup() {   # load the driver and give each radio its namespace and name
    insmod "$ko" || return 1
    ip link set "$(ifname toysmac0)" name ap0
    ip link set "$(ifname toysmac1)" name sta0
    lab_ns ap toysmac0 && lab_ns sta toysmac1
}
associate() {
    ap hostapd -B -P "$conf/hostapd.pid" "$conf/hostapd.conf" >"$OUT/hostapd.log" 2>&1
    sta wpa_supplicant -B -i sta0 -c "$conf/wpas.conf" -P "$conf/wpas.pid" >"$OUT/wpas.log" 2>&1
    lab_wait 15 completed
}
stop_daemons() {
    kill "$(cat "$conf/hostapd.pid")" "$(cat "$conf/wpas.pid")" 2>/dev/null
    lab_wait 5 sh -c '! pgrep -x hostapd && ! pgrep -x wpa_supplicant'
}

echo "== load"
setup
echo 1 >"$trace/events/toysmac/toysmac_air/enable"
run iw phy toysmac0 info >"$OUT/phy.txt"

echo "== associate"
associate
ap ip addr add 10.16.0.1/24 dev ap0
sta ip addr add 10.16.0.2/24 dev sta0
run ip netns exec sta wpa_cli -i sta0 status | tee "$OUT/status.txt"

echo "== traffic"
run ip netns exec sta ping -c 10 -i 0.2 -W 1 10.16.0.1 | tee "$OUT/ping.txt"
run ip netns exec ap iw dev ap0 station dump | tee "$OUT/station.txt"
run ip netns exec sta iw dev sta0 link | tee "$OUT/link.txt"
echo 0 >"$trace/events/toysmac/toysmac_air/enable"
grep toysmac_air: "$trace/trace" >"$OUT/air.txt"
for r in 0 1; do
    for f in tx_frames rx_frames beacons; do
        echo "toysmac$r $f $(cat /sys/kernel/debug/ieee80211/toysmac$r/toy_$f)"
    done
done | tee "$OUT/counters.txt"

echo "== clean shutdown"
stop_daemons
ip netns del ap; ip netns del sta
rmmod toysmac && echo "clean" >"$OUT/unload.txt"

echo "== unload under traffic, 3 times"
rounds=0
for _ in 1 2 3; do
    setup || break
    associate || break
    ap ip addr add 10.16.0.1/24 dev ap0
    sta ip addr add 10.16.0.2/24 dev sta0
    sta ping -q -f -w 5 10.16.0.1 >/dev/null 2>&1 &
    sleep 1
    rmmod toysmac && rounds=$((rounds + 1))
    stop_daemons
    wait
    ip netns del ap; ip netns del sta
done
echo "$rounds" >"$OUT/reload-rounds.txt"
{ lsmod | grep toysmac; ls /sys/class/ieee80211; } >"$OUT/leftovers.txt"
dmesg | grep -E 'KASAN|BUG:|WARNING:|INFO: |possible recursive|possible circular' >"$OUT/alerts.txt"
echo "done" >"$OUT/finished.txt"
