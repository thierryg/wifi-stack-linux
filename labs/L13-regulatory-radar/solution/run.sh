#!/bin/sh
# L13 solution: regulatory hints, then a simulated radar on a DFS channel.
# SPDX-License-Identifier: BSD-3-Clause
set -eu

# Part A runs first, on radios that send their own driver hints:
# regtest=3 is HWSIM_REGTEST_DIFF_COUNTRY (mac80211_hwsim_main.c).
HWSIM_ARGS="radios=3 regtest=3"
. labs/common/env.sh

echo "## A1. Two drivers ask for two different countries"
lab_wait 10 sh -c "iw reg get | grep -q '^country 98'"
iw reg get > "$OUT/reg-driver-hints.txt"
run cat "$OUT/reg-driver-hints.txt"

echo "## A2. The user hint, on radios without a driver hint"
# An intersection is sticky: cfg80211 ignores user hints after it. Start again.
rmmod mac80211_hwsim mac80211 cfg80211
modprobe mac80211_hwsim radios=2
lab_wait 10 test -d /sys/class/net/wlan1
printf 'country\tchannel\tstate\n' > "$OUT/channels.tsv"
for cc in US FR JP; do
    iw reg set "$cc"
    lab_wait 5 sh -c "iw reg get | sed -n '/^global/,/^\$/p' | grep -q '^country $cc'"
    phy=$(iw dev wlan0 info | awk '/wiphy/ { print "phy" $2 }')
    iw phy "$phy" channels > "$OUT/channels-$cc.txt"
    # Channel numbers are not unique: 149 also exists in the 6 GHz band
    for ch in 12 14 36 52 100 149; do
        awk -v cc="$cc" -v ch="$ch" '
            $1 == "*" { on = ($4 == "[" ch "]" && $2 > 2400 && $2 < 5900); if (on) st = /disabled/ ? "disabled" : "enabled" }
            on && /No IR/ { st = st ",no-IR" }
            on && /Radar detection/ { st = st ",radar" }
            END { print cc "\t" ch "\t" (st ? st : "absent") }' "$OUT/channels-$cc.txt" \
            >> "$OUT/channels.tsv"
    done
done
run cat "$OUT/channels.tsv"

echo "## B1. AP on channel 52: 60 s channel availability check"
iw reg set FR
cat > "$OUT/hostapd.conf" <<'EOF'
interface=wlan0
driver=nl80211
ctrl_interface=/run/hostapd
ssid=lab-dfs
country_code=FR
ieee80211d=1
ieee80211h=1
hw_mode=a
channel=52
ieee80211n=1
wmm_enabled=1
wpa=2
wpa_key_mgmt=SAE
rsn_pairwise=CCMP
ieee80211w=2
sae_password=labpass123
sae_pwe=1
EOF
hostapd -B -t -f "$OUT/hostapd.log" "$OUT/hostapd.conf"
lab_wait 80 grep -q AP-ENABLED "$OUT/hostapd.log"
run grep -E 'DFS|AP-ENABLED' "$OUT/hostapd.log"
iw dev wlan0 info > "$OUT/ap-before.txt"
run cat "$OUT/ap-before.txt"

echo "## B2. A station follows the AP"
cat > "$OUT/sta.conf" <<'EOF'
ctrl_interface=/run/wpa_supplicant
sae_pwe=1
network={
    ssid="lab-dfs"
    key_mgmt=SAE
    ieee80211w=2
    sae_password="labpass123"
    scan_freq=5260
}
EOF
wpa_supplicant -B -t -i wlan1 -c "$OUT/sta.conf" -f "$OUT/wpas.log"
lab_wait 20 sh -c "wpa_cli -i wlan1 status | grep -q wpa_state=COMPLETED"

echo "## B3. Radar"
phy=$(iw dev wlan0 info | awk '/wiphy/ { print "phy" $2 }')
echo 1 > "/sys/kernel/debug/ieee80211/$phy/hwsim/dfs_simulate_radar"
lab_wait 15 grep -q 'DFS-NEW-CHANNEL' "$OUT/hostapd.log"
lab_wait 15 sh -c "! iw dev wlan0 info | grep -q 'channel 52 '"
sleep 2
runs "sed -n '/RADAR/,\$p' $OUT/hostapd.log"
iw dev wlan0 info > "$OUT/ap-after.txt"
iw dev wlan1 link > "$OUT/sta-after.txt"
iw phy "$phy" channels | grep -A6 -F '[52]' > "$OUT/channel52-after.txt"
run cat "$OUT/ap-after.txt"
run cat "$OUT/sta-after.txt"
run cat "$OUT/channel52-after.txt"
