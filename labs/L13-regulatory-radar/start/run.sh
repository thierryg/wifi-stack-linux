#!/bin/sh
# L13 start: the AP avoids the subject by using channel 36. Complete the TODO items.
# SPDX-License-Identifier: BSD-3-Clause
set -eu

# Part A runs first, on radios that send their own driver hints:
# regtest=3 is HWSIM_REGTEST_DIFF_COUNTRY (mac80211_hwsim_main.c).
HWSIM_ARGS="radios=3 regtest=3"
. labs/common/env.sh

echo "## A1. Two drivers ask for two different countries"
# TODO 1: save the output of `iw reg get` to $OUT/reg-driver-hints.txt

echo "## A2. The user hint, on radios without a driver hint"
# An intersection is sticky: cfg80211 ignores user hints after it. Start again.
rmmod mac80211_hwsim mac80211 cfg80211
modprobe mac80211_hwsim radios=2
lab_wait 10 test -d /sys/class/net/wlan1
# TODO 2: for US, FR and JP, write country<TAB>channel<TAB>state lines to
#         $OUT/channels.tsv, for channels 12, 14, 36, 52, 100 and 149

echo "## B1. AP"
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
channel=36
ieee80211n=1
wmm_enabled=1
wpa=2
wpa_key_mgmt=SAE
rsn_pairwise=CCMP
ieee80211w=2
sae_password=labpass123
sae_pwe=1
EOF
# TODO 3: move the AP to channel 52 and wait for the end of the CAC
hostapd -B -t -f "$OUT/hostapd.log" "$OUT/hostapd.conf"
lab_wait 80 grep -q AP-ENABLED "$OUT/hostapd.log"
run grep AP-ENABLED "$OUT/hostapd.log"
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
    scan_freq=5180
}
EOF
wpa_supplicant -B -t -i wlan1 -c "$OUT/sta.conf" -f "$OUT/wpas.log"
lab_wait 20 sh -c "wpa_cli -i wlan1 status | grep -q wpa_state=COMPLETED"

echo "## B3. Radar"
# TODO 4: simulate a radar, then record ap-after.txt, sta-after.txt and
#         channel52-after.txt in $OUT
