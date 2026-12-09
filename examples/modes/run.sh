#!/bin/sh
# run.sh - demonstrate the 802.11 operating modes / nl80211 interface types on
# mac80211_hwsim virtual radios, inside the lab VM (lab/vm.sh). One section per
# invocation so each gets a fresh kernel and fresh radios:
#
#   sh examples/modes/run.sh <section>
#
# section = iflist | infra | ibss | mesh | monitor | p2p | ocb | fouraddr
#
# Everything runs on virtual radios; it never touches host Wi-Fi. What is real
# vs synthetic on hwsim is documented in lab/wifi-env.sh and LAB-USAGE.md.
# SPDX-License-Identifier: BSD-3-Clause

_section=${1:-iflist}

# _mode_down IFACE: take an interface down so its type can be changed.
_mode_down() { ip link set "$1" down 2>/dev/null; }

case "$_section" in
iflist)
    WIFI_RADIOS=1 . lab/wifi-env.sh
    echo "### iw dev - interfaces on the virtual radio"
    run iw dev
    echo
    echo "### supported interface modes (nl80211 iftypes this driver advertises)"
    runs 'iw phy phy0 info | grep -A 30 "Supported interface modes"'
    echo
    echo "### valid interface combinations (how many VIFs of each type at once)"
    runs 'iw phy phy0 info | grep -A 12 "valid interface combinations"'
    echo
    echo "### software / self-managed iftypes and extra capabilities"
    runs 'iw phy phy0 info | grep -A 8 "software interface modes"'
    wifi_stop
    ;;

infra)
    WIFI_RADIOS=2 . lab/wifi-env.sh
    echo "### Infrastructure BSS: an AP (hostapd) on wlan0, a STA on wlan1"
    wifi_ap wpa2 wlan0 lab-infra 6
    run iw dev wlan0 info
    wifi_sta wpa2 wlan1 lab-infra
    echo
    echo "### the station side (NL80211_IFTYPE_STATION)"
    run iw dev wlan1 info
    run iw dev wlan1 link
    echo
    echo "### who each side sees (station dump)"
    echo "# from the STA: the AP it is associated to"
    run iw dev wlan1 station dump
    echo "# from the AP: the associated client"
    run iw dev wlan0 station dump
    wifi_stop
    ;;

ibss)
    WIFI_RADIOS=2 . lab/wifi-env.sh
    echo "### Ad-hoc / IBSS (NL80211_IFTYPE_ADHOC): no AP, peers join a cell"
    for _if in wlan0 wlan1; do
        _mode_down "$_if"
        run iw dev "$_if" set type ibss
        ip link set "$_if" up
        run iw dev "$_if" ibss join lab-ibss 2412 HT20
    done
    echo
    echo "### wait for the two stations to find each other, then verify"
    _wifi_wait "ibss peer" 100 \
        sh -c 'iw dev wlan0 station dump 2>/dev/null | grep -q Station'
    run iw dev wlan0 info
    run iw dev wlan0 link
    run iw dev wlan0 station dump
    run iw dev wlan0 ibss leave
    run iw dev wlan1 ibss leave
    wifi_stop
    ;;

mesh)
    WIFI_RADIOS=2 . lab/wifi-env.sh
    echo "### Mesh / 802.11s (NL80211_IFTYPE_MESH_POINT): two peering mesh points"
    for _if in wlan0 wlan1; do
        _mode_down "$_if"
        run iw dev "$_if" set type mp
        ip link set "$_if" up
        run iw dev "$_if" mesh join lab-mesh freq 2412 HT20
    done
    echo
    echo "### wait for peering, then verify peer link + HWMP path selection"
    _wifi_wait "mesh peer" 100 \
        sh -c 'iw dev wlan0 station dump 2>/dev/null | grep -q Station'
    run iw dev wlan0 info
    run iw dev wlan0 station dump
    echo "# mesh path table (HWMP) - next hop per destination"
    run iw dev wlan0 mpath dump
    echo "# mesh proxy paths (stations reachable through a mesh gate)"
    run iw dev wlan0 mpp dump
    run iw dev wlan0 mesh leave
    run iw dev wlan1 mesh leave
    wifi_stop
    ;;

monitor)
    WIFI_RADIOS=1 . lab/wifi-env.sh
    echo "### Monitor (NL80211_IFTYPE_MONITOR): entering the mode (capture: Ch.17)"
    echo "# (a) add a dedicated monitor vif beside the managed interface"
    run iw phy phy0 interface add mon0 type monitor
    run ip link set mon0 up
    run iw dev mon0 info
    run iw dev
    run iw dev mon0 del
    echo
    echo "# (b) convert the managed interface in place"
    _mode_down wlan0
    run iw dev wlan0 set type monitor
    ip link set wlan0 up
    run iw dev wlan0 info
    echo "# monitor flags are set when the vif is created, e.g.:"
    echo '#   iw phy phy0 interface add mon0 type monitor flags control otherbss'
    wifi_stop
    ;;

p2p)
    WIFI_RADIOS=2 . lab/wifi-env.sh
    echo "### Wi-Fi Direct / P2P: wpa_supplicant p2p_* on two hwsim radios"
    for _n in 0 1; do
        _if=wlan$_n
        {
            echo "ctrl_interface=/run/wpa_supplicant"
            echo "update_config=1"
            echo "device_name=lab-p2p-$_n"
            echo "device_type=1-0050F204-1"
            echo "p2p_go_intent=$([ "$_n" = 0 ] && echo 7 || echo 1)"
            echo "p2p_no_group_iface=1"
        } > /tmp/wifi/p2p-$_if.conf
        wpa_supplicant -B -i "$_if" -c /tmp/wifi/p2p-$_if.conf \
            -P /tmp/wifi/p2p-$_if.pid >/tmp/wifi/p2p-$_if.log 2>&1
    done
    _wifi_wait "p2p ctrl socket" 100 \
        sh -c 'wpa_cli -i wlan0 ping 2>/dev/null | grep -q PONG'
    echo "### the non-netdev P2P-Device (NL80211_IFTYPE_P2P_DEVICE)"
    runs 'iw dev | grep -A2 -i p2p'
    echo
    echo "### discovery: p2p_find on both, then list discovered peers"
    run wpa_cli -i wlan0 p2p_find
    run wpa_cli -i wlan1 p2p_find
    sleep 6
    run wpa_cli -i wlan0 p2p_peers
    run wpa_cli -i wlan1 p2p_peers
    echo
    echo "### GO negotiation (PBC) - attempt on hwsim"
    _peer=$(wpa_cli -i wlan0 p2p_peers 2>/dev/null | grep -Ei '^([0-9a-f]{2}:){5}' | head -1)
    if [ -n "$_peer" ]; then
        run wpa_cli -i wlan0 p2p_stop_find
        run wpa_cli -i wlan1 p2p_connect "$_peer" pbc go_intent=1
        _peer0=$(wpa_cli -i wlan1 p2p_peers 2>/dev/null \
            | grep -Ei '^([0-9a-f]{2}:){5}' | head -1)
        run wpa_cli -i wlan0 p2p_connect "$_peer0" pbc go_intent=7
        sleep 6
        echo "# resulting interfaces / groups (a P2P-GO or P2P-Client vif if it formed)"
        run iw dev
        run wpa_cli -i wlan0 status
        run wpa_cli -i wlan1 status
    else
        echo "[no P2P peer discovered on hwsim; GO negotiation not attempted]"
    fi
    wpa_cli -i wlan0 terminate >/dev/null 2>&1
    wpa_cli -i wlan1 terminate >/dev/null 2>&1
    wifi_stop
    ;;

ocb)
    WIFI_RADIOS=2 . lab/wifi-env.sh
    echo "### OCB / 802.11p V2X (NL80211_IFTYPE_OCB): outside the context of a BSS"
    run iw reg get
    for _if in wlan0 wlan1; do
        _mode_down "$_if"
        run iw dev "$_if" set type ocb
        ip link set "$_if" up
        run iw dev "$_if" ocb join 5900 10MHz
    done
    sleep 2
    run iw dev wlan0 info
    run iw dev wlan0 station dump
    run iw dev wlan0 ocb leave
    run iw dev wlan1 ocb leave
    wifi_stop
    ;;

fouraddr)
    WIFI_RADIOS=3 . lab/wifi-env.sh
    echo "### 4-address / WDS bridging and TDLS"
    echo "# (a) 4addr station: AP with wds_sta=1, STA in 4-address mode"
    _conf=/tmp/wifi/hostapd-wds.conf
    {
        echo "interface=wlan0"
        echo "driver=nl80211"
        echo "ctrl_interface=/var/run/hostapd"
        echo "ssid=lab-wds"
        echo "hw_mode=g"
        echo "channel=6"
        echo "ieee80211n=1"
        echo "wpa=2"
        echo "wpa_key_mgmt=WPA-PSK"
        echo "rsn_pairwise=CCMP"
        echo "wpa_passphrase=$WIFI_PSK"
        echo "wds_sta=1"
        echo "wds_bridge=br-lab"
    } > "$_conf"
    hostapd -B -P /tmp/wifi/hostapd-wds.pid "$_conf" >/tmp/wifi/hostapd-wds.log 2>&1
    _wifi_wait "wds AP" 100 \
        sh -c 'hostapd_cli -i wlan0 status 2>/dev/null | grep -q state=ENABLED'
    echo "[wds AP on wlan0]"
    _mode_down wlan1
    run iw dev wlan1 set 4addr on
    ip link set wlan1 up
    run iw dev wlan1 info
    _wifi_wpas_conf /tmp/wifi/wpas-wlan1.conf wpa2 lab-wds
    wpa_supplicant -B -i wlan1 -c /tmp/wifi/wpas-wlan1.conf \
        -P /tmp/wifi/wpas-wlan1.pid >/tmp/wifi/wpas-wlan1.log 2>&1
    _wifi_wait "4addr assoc" 150 \
        sh -c 'wpa_cli -i wlan1 status 2>/dev/null | grep -q wpa_state=COMPLETED'
    run iw dev wlan1 link
    echo "# on the AP, a 4addr client shows as a wds interface it created:"
    run iw dev
    echo
    echo "# (b) TDLS: a second station on the same AP, then tdls_* between them"
    _wifi_wpas_conf /tmp/wifi/wpas-wlan2.conf wpa2 lab-wds
    wpa_supplicant -B -i wlan2 -c /tmp/wifi/wpas-wlan2.conf \
        -P /tmp/wifi/wpas-wlan2.pid >/tmp/wifi/wpas-wlan2.log 2>&1
    _wifi_wait "sta2 assoc" 150 \
        sh -c 'wpa_cli -i wlan2 status 2>/dev/null | grep -q wpa_state=COMPLETED'
    _mac2=$(cat /sys/class/net/wlan2/address)
    _mac1=$(cat /sys/class/net/wlan1/address)
    run wpa_cli -i wlan1 tdls_discover "$_mac2"
    run wpa_cli -i wlan1 tdls_setup "$_mac2"
    sleep 3
    run wpa_cli -i wlan1 status
    echo "# TDLS peer info (empty if the link did not come up on hwsim):"
    runs "iw dev wlan1 station get $_mac2"
    wpa_cli -i wlan1 terminate >/dev/null 2>&1
    wpa_cli -i wlan2 terminate >/dev/null 2>&1
    wifi_stop
    ;;

*)
    echo "unknown section: $_section" >&2
    exit 2
    ;;
esac
