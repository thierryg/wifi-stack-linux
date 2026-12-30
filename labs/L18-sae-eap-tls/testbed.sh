#!/bin/sh
# testbed.sh - run the four attempts of L18 with the files of $CONF.
#
# $CONF holds sae-ap.conf, sae-sta.conf, eap-ap.conf and eap-sta.conf. The two
# rogue access points are eap-ap.conf with another certificate: only the
# station configuration decides what happens when it meets them.
# SPDX-License-Identifier: BSD-3-Clause
: "${CONF:?directory that holds the four configuration files}"
HWSIM_ARGS="radios=3"
. labs/common/env.sh
pki=/tmp/l18-pki

# start_ap NAME: hostapd in namespace "aps"
start_ap() {
    ip netns exec aps hostapd -B -t -P "/run/$1.pid" -f "$OUT/$1.log" "$OUT/$1.conf"
    lab_wait 10 grep -q AP-ENABLED "$OUT/$1.log"
}
stop_ap() {
    kill "$(cat "/run/$1.pid")"
    lab_wait 5 sh -c "[ ! -e /run/$1.pid ]"
}
# attempt NAME ADDRESS: connect wlan2 with $OUT/NAME.conf, wait for a verdict,
# save the status, then try to reach ADDRESS
attempt() {
    wpa_cli -i wlan2 terminate >/dev/null 2>&1 || true
    lab_wait 5 sh -c '! pgrep -x wpa_supplicant'
    ip addr flush dev wlan2
    ip addr add "${2%.*}.2/24" dev wlan2
    wpa_supplicant -B -t -i wlan2 -c "$OUT/$1.conf" -f "$OUT/$1.log"
    lab_wait 20 grep -Eq 'CTRL-EVENT-(CONNECTED|EAP-FAILURE)' "$OUT/$1.log" || true
    wpa_cli -i wlan2 status > "$OUT/$1-status.txt"
    ping -c 3 -i 0.2 -W 1 -q "$2" > "$OUT/$1-ping.txt" 2>&1 || true
    runs "grep -E 'CTRL-EVENT-(EAP|CONN)' $OUT/$1.log | head -12"
    run cat "$OUT/$1-status.txt"
    runs "grep loss $OUT/$1-ping.txt"
}
# rogue NAME CERTIFICATE: the enterprise AP, impersonated
rogue() {
    sed -e "s|^server_cert=.*|server_cert=$pki/$2.pem|" \
        -e "s|^private_key=.*|private_key=$pki/$2.key|" "$OUT/eap-ap.conf" > "$OUT/$1-ap.conf"
    cp "$OUT/eap-sta.conf" "$OUT/$1.conf"
    start_ap "$1-ap"
    attempt "$1" 10.18.2.1
    stop_ap "$1-ap"
}

lab_ns aps phy0 phy1
cp "$CONF"/*.conf "$OUT/"
printf '* TLS\n' > /tmp/l18.eap_user

echo "## 1. Certificates, made now and thrown away with the VM"
sh "$LAB/make-pki.sh" "$pki" > "$OUT/pki.txt"
run cat "$OUT/pki.txt"

echo "## 2. WPA3-Personal"
start_ap sae-ap
ip netns exec aps ip addr add 10.18.1.1/24 dev wlan0
attempt sae-sta 10.18.1.1
stop_ap sae-ap

echo "## 3. Enterprise network, EAP-TLS"
start_ap eap-ap
ip netns exec aps ip addr add 10.18.2.1/24 dev wlan1
attempt eap-sta 10.18.2.1
stop_ap eap-ap

echo "## 4. Rogue AP 1: right server name, unknown CA"
rogue rogue-ca rogue

echo "## 5. Rogue AP 2: trusted CA, certificate of another server"
rogue rogue-name other
