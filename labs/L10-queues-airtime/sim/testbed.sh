#!/bin/sh
# testbed.sh - simulated fallback of L10: one AP, a near and a far station.
#
# wmediumd gives every frame a duration that depends on its rate, and one
# shared medium. The kernel code is the real mac80211. The radio, the medium
# and therefore every latency figure are SIMULATED.
# Sourced by run.sh after labs/common/env.sh (HWSIM_ARGS="radios=3").
# SPDX-License-Identifier: BSD-3-Clause
echo "## Test bed (SIMULATED radio and medium)"
cp -r "$LAB/sim" /tmp/aql
make -s -C /tmp/aql > "$OUT/module-build.log" 2>&1 || { cat "$OUT/module-build.log"; exit 1; }
insmod /tmp/aql/aql_hwsim.ko ifname=wlan0

# SNR in dB: 40 for the near station, 9 for the far one. The stations do not
# talk to each other. wmediumd names a radio by its second address (42:...).
cat > "$OUT/wmediumd.cfg" <<'EOF'
ifaces : {
    ids = [ "42:00:00:00:00:00", "42:00:00:00:01:00", "42:00:00:00:02:00" ];
    links = ( (0, 1, 40), (0, 2, 9), (1, 2, 9) );
};
EOF
# Use that second address on the interface too. After each scan, hwsim announces
# that the scan address (here the interface address) is gone, and wmediumd then
# stops delivering unicast frames to it. It never forgets the 42:... addresses.
for i in 0 1 2; do
    ip link set "wlan$i" down
    ip link set "wlan$i" address "42:00:00:00:0$i:00"
done
wmediumd -c "$OUT/wmediumd.cfg" > /tmp/wmediumd.log 2>&1 & wmediumd=$!
sleep 1; kill -0 "$wmediumd"

lab_ns ap phy0; lab_ns near phy1; lab_ns far phy2
cat > "$OUT/hostapd.conf" <<'EOF'
interface=wlan0
driver=nl80211
ctrl_interface=/run/hostapd
ssid=lab-airtime
country_code=US
hw_mode=a
channel=36
wmm_enabled=1
wpa=2
wpa_key_mgmt=SAE
rsn_pairwise=CCMP
ieee80211w=2
sae_password=labpass123
sae_pwe=1
EOF
cat > "$OUT/sta.conf" <<'EOF'
ctrl_interface=/run/wpa_supplicant
sae_pwe=1
network={
    ssid="lab-airtime"
    key_mgmt=SAE
    ieee80211w=2
    sae_password="labpass123"
    scan_freq=5180
}
EOF
ip netns exec ap hostapd -B -t -f "$OUT/hostapd.log" "$OUT/hostapd.conf"
lab_wait 20 grep -q AP-ENABLED "$OUT/hostapd.log"
ip netns exec ap ip addr add 10.10.0.1/24 dev wlan0
n=1
for s in near far; do
    ip netns exec "$s" wpa_supplicant -B -t -i "wlan$n" -c "$OUT/sta.conf" -f "$OUT/wpas-$s.log"
    lab_wait 40 grep -q CTRL-EVENT-CONNECTED "$OUT/wpas-$s.log"
    n=$((n + 1))
    ip netns exec "$s" ip addr add "10.10.0.$n/24" dev "wlan$((n - 1))"
    ip netns exec "$s" python3 "$LAB/load.py" sink 5001 > "$OUT/sink-$s.txt" &
done
ip netns exec ap ping -c 5 -i 0.2 -W 2 -q 10.10.0.2 | grep loss
ip netns exec ap ping -c 5 -i 0.2 -W 2 -q 10.10.0.3 | grep loss
export PHY=phy0 IFACE=wlan0 PREFIX="ip netns exec ap"
measure() { sh "$LAB/measure.sh" simulated "$@" 10.10.0.2 10.10.0.3; }
