#!/bin/sh
# testbed.sh - two access points on one bridge, and one station (L17).
# Sourced by run.sh after labs/common/env.sh. Everything under test is in the
# script that watches the station; this file only provides the network.
# SPDX-License-Identifier: BSD-3-Clause

# l17_ap INDEX CHANNEL: AP on wlanINDEX, namespace "net", bridge br0
l17_ap() {
    cat > "$OUT/ap$1.conf" <<EOF
interface=wlan$1
bridge=br0
driver=nl80211
ctrl_interface=/run/hostapd
ssid=lab-roam
hw_mode=g
channel=$2
ieee80211n=1
wmm_enabled=1
bss_transition=1
wpa=2
wpa_key_mgmt=SAE
rsn_pairwise=CCMP
ieee80211w=2
sae_password=labpass123
sae_pwe=1
EOF
    ip netns exec net hostapd -B -t -P "/run/ap$1.pid" -f "$OUT/ap$1.log" "$OUT/ap$1.conf"
    lab_wait 10 grep -q AP-ENABLED "$OUT/ap$1.log"
}

l17_testbed() {
    lab_ns net phy0 phy1
    ip netns exec net ip link add br0 type bridge
    ip netns exec net ip addr add 10.17.0.1/24 dev br0
    ip netns exec net ip link set br0 up
    l17_ap 0 1
    l17_ap 1 6
    cat > "$OUT/sta.conf" <<'EOF'
ctrl_interface=/run/wpa_supplicant
sae_pwe=1
network={
    ssid="lab-roam"
    key_mgmt=SAE
    ieee80211w=2
    sae_password="labpass123"
}
EOF
    bssid0=$(ip netns exec net cat /sys/class/net/wlan0/address)
    bssid1=$(ip netns exec net cat /sys/class/net/wlan1/address)
    export bssid0 bssid1
    station=$(cat /sys/class/net/wlan2/address)
    ip addr add 10.17.0.2/24 dev wlan2
    wpa_supplicant -B -t -i wlan2 -c "$OUT/sta.conf" -f "$OUT/wpas.log"
}

# l17_steer FROM TO CHANNEL: AP wlanFROM asks the station to move to BSSID TO
# (BSS Transition Management request, 802.11v). neighbor= is the BSSID, the
# BSSID information, the operating class, the channel, and the PHY type.
l17_steer() {
    ip netns exec net hostapd_cli -i "wlan$1" bss_tm_req "$station" \
        pref=1 abridged=1 "neighbor=$2,0x0000,81,$3,7"
}
