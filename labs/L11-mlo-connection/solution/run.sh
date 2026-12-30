#!/bin/sh
# L11 solution: an AP MLD with two links and a station MLD that uses both.
# SPDX-License-Identifier: BSD-3-Clause
set -eu
HWSIM_ARGS="radios=2 channels=2 mlo=1"
. labs/common/env.sh

# ap_link FILE HW_MODE CHANNEL: one configuration file per link. Both name the
# same interface; mld_ap=1 makes hostapd add the BSS as a link of one MLD.
ap_link() {
    cat > "$1" <<EOF
interface=wlan0
driver=nl80211
ctrl_interface=/run/hostapd
ssid=lab-mlo
country_code=US
hw_mode=$2
channel=$3
ieee80211n=1
ieee80211ac=1
ieee80211ax=1
ieee80211be=1
wmm_enabled=1
mld_ap=1
wpa=2
wpa_key_mgmt=SAE-EXT-KEY
rsn_pairwise=GCMP-256
group_mgmt_cipher=BIP-GMAC-256
sae_password=labpass123
sae_pwe=1
ieee80211w=2
beacon_prot=1
EOF
}

echo "## 1. The radios support MLO"
runs "iw phy phy0 info | grep -E 'MLO|EHT Iftypes' | sort -u"
iw reg set US

echo "## 2. AP MLD with two links"
lab_ns ap phy0
ap_link "$OUT/ap-link0.conf" g 1
ap_link "$OUT/ap-link1.conf" a 36
ip netns exec ap hostapd -B -f "$OUT/hostapd.log" "$OUT/ap-link0.conf" "$OUT/ap-link1.conf"
lab_wait 20 sh -c "[ \$(ip netns exec ap iw dev wlan0 info | grep -cE 'channel (1|36) ') -eq 2 ]"
run ip netns exec ap iw dev wlan0 info
ip netns exec ap ip addr add 10.11.0.1/24 dev wlan0

echo "## 3. Station MLD"
cat > "$OUT/sta.conf" <<'EOF'
ctrl_interface=/run/wpa_supplicant
sae_pwe=1
network={
    ssid="lab-mlo"
    key_mgmt=SAE-EXT-KEY
    pairwise=GCMP-256
    group=GCMP-256
    group_mgmt=BIP-GMAC-256
    sae_password="labpass123"
    ieee80211w=2
    beacon_prot=1
}
EOF
wpa_supplicant -B -i wlan1 -c "$OUT/sta.conf" -f "$OUT/wpas.log"
lab_wait 30 sh -c "wpa_cli -i wlan1 status | grep -q wpa_state=COMPLETED"
ip addr add 10.11.0.2/24 dev wlan1
wpa_cli -i wlan1 status > "$OUT/status.txt"
wpa_cli -i wlan1 mlo_status > "$OUT/mlo-status.txt"
run cat "$OUT/status.txt"
run cat "$OUT/mlo-status.txt"

echo "## 4. Valid links and active links"
links=/sys/kernel/debug/ieee80211/phy1/netdev:wlan1/active_links
lab_wait 10 grep -qx 0x3 "$links"
cat "$links" > "$OUT/active-links.txt"
run cat "$links"

echo "## 5. Traffic, then statistics per link"
ping -i 0.02 -c 200 -q 10.11.0.1 > "$OUT/ping.txt"
run cat "$OUT/ping.txt"
iw dev wlan1 link > "$OUT/iw-link.txt"
iw dev wlan1 station dump > "$OUT/iw-station.txt"
run cat "$OUT/iw-link.txt"
run cat "$OUT/iw-station.txt"
python3 "$LAB/mlo-stats.py" wlan1 > "$OUT/links.tsv"
run cat "$OUT/links.tsv"

echo "## 6. Use one link, then both again (debug interface)"
echo 0x1 > "$links"; run cat "$links"
python3 "$LAB/mlo-stats.py" wlan1 > "$OUT/links-one-before.tsv"
runs "ping -i 0.02 -c 100 -q 10.11.0.1 | tail -2"
python3 "$LAB/mlo-stats.py" wlan1 > "$OUT/links-one-after.tsv"
echo 0x3 > "$links"; run cat "$links"
echo "# received packets per link: link, before, after (link 0 only was active)"
paste "$OUT/links-one-before.tsv" "$OUT/links-one-after.tsv" |
    awk -F '\t' 'NR > 1 { print $2 "\t" $5 "\t" $14 }'
