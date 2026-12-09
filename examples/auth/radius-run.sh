#!/bin/sh
# radius-run.sh - the real RADIUS/AAA path, run INSIDE the lab VM after
# examples/auth/radius-setup.sh has installed and configured FreeRADIUS in the
# container (FreeRADIUS is not in the base lab image, so this is not part of
# "make lab"; see radius-setup.sh for the throw-away wifi-auth- container).
#
# Topology (all virtual radios, mac80211_hwsim):
#   wpa_supplicant (wlan1)  --EAPOL/EAP-->  hostapd (wlan0, authenticator)
#   hostapd  --EAP over RADIUS (UDP 1812)-->  FreeRADIUS (127.0.0.1, server)
#
# It shows: FreeRADIUS loaded (radiusd -X), a PAP Access-Accept via radtest,
# then a full PEAP-MSCHAPv2 association whose Access-Accept carries the keying
# material in MS-MPPE-Recv-Key / MS-MPPE-Send-Key (the MSK the AP turns into the
# PMK, Sec 13.5 / 13.7). TEST credentials and certificates only.
# SPDX-License-Identifier: BSD-3-Clause
set -u
# shellcheck source=/dev/null
WIFI_RADIOS=2 . lab/wifi-env.sh

TMP=/tmp/wifi
RESDIR=results
PKI=/work/examples/auth/pki
mkdir -p "$RESDIR" /var/run/freeradius /var/log/freeradius

{
echo "## FreeRADIUS version and the EAP/MSCHAP modules it loaded"
run freeradius -v

echo
echo "## start FreeRADIUS in full debug (radiusd -X) in the background"
freeradius -X > "$TMP/radiusd.log" 2>&1 &
_wifi_wait "FreeRADIUS ready" 300 \
    sh -c "grep -q 'Ready to process requests' $TMP/radiusd.log" \
    || { echo "[FreeRADIUS did not come up]"; tail -20 "$TMP/radiusd.log"; }
echo "[FreeRADIUS: $(grep -c 'Ready to process requests' "$TMP/radiusd.log") ready]"

echo
echo "## PAP sanity check with radtest: an Access-Request -> Access-Accept"
run radtest bob test 127.0.0.1 0 testing123
} > "$RESDIR/auth-radius.txt" 2>&1

# --- the AP as a RADIUS client, driving a PEAP-MSCHAPv2 association ----------
cat > "$TMP/hostapd-radius.conf" <<EOF
interface=wlan0
driver=nl80211
ctrl_interface=/var/run/hostapd
ssid=lab-ent
hw_mode=g
channel=6
ieee80211n=1
wpa=2
wpa_key_mgmt=WPA-EAP
rsn_pairwise=CCMP
ieee80211w=1
ieee8021x=1
own_ip_addr=127.0.0.1
nas_identifier=lab-ap
auth_server_addr=127.0.0.1
auth_server_port=1812
auth_server_shared_secret=testing123
acct_server_addr=127.0.0.1
acct_server_port=1813
acct_server_shared_secret=testing123
EOF

cat > "$TMP/wpas-radius.conf" <<EOF
ctrl_interface=/run/wpa_supplicant
network={
    ssid="lab-ent"
    key_mgmt=WPA-EAP
    ieee80211w=1
    eap=PEAP
    identity="peapuser"
    anonymous_identity="anonymous"
    password="peappass"
    ca_cert="$PKI/ca.pem"
    phase2="auth=MSCHAPV2"
}
EOF

{
echo
echo "## hostapd configured to use the RADIUS server (not its own EAP server):"
runs "grep -E 'auth_server|ieee8021x|key_mgmt|nas_identifier' $TMP/hostapd-radius.conf"

hostapd -dd -B -P "$TMP/hostapd-radius.pid" -f "$TMP/hostapd-radius.log" \
    "$TMP/hostapd-radius.conf" >/dev/null 2>&1
_wifi_wait "hostapd (RADIUS client)" 200 \
    sh -c "hostapd_cli -i wlan0 status 2>/dev/null | grep -q state=ENABLED"

wpa_supplicant -dd -B -i wlan1 -c "$TMP/wpas-radius.conf" \
    -f "$TMP/wpas-radius.log" >/dev/null 2>&1
if _wifi_wait "PEAP association via RADIUS" 250 \
        sh -c "wpa_cli -i wlan1 status 2>/dev/null | grep -q wpa_state=COMPLETED"; then
    echo "[station associated via RADIUS-backed PEAP-MSCHAPv2]"
else
    echo "[association did not complete]"; tail -8 "$TMP/wpas-radius.log"
fi

echo
echo "## station: negotiated key_mgmt and EAP result"
runs "wpa_cli -i wlan1 status | grep -E 'wpa_state|key_mgmt|EAP|pairwise|Selected'"
echo
echo "## supplicant TLS/EAP trace (server-cert validation):"
runs "grep -aE 'CTRL-EVENT-EAP-PEER-CERT|CTRL-EVENT-EAP|SSL: SSL3 alert|EAP-PEAP|Phase 2|CTRL-EVENT-CONNECTED' $TMP/wpas-radius.log | head -15"

echo
echo "## the RADIUS exchange as FreeRADIUS saw it (radiusd -X):"
runs "grep -aE 'Received Access-Request|Sent Access-(Challenge|Accept|Reject)|Login OK|Auth-Type|^\\(.*\\) (Login|Sent|Received)' $TMP/radiusd.log | head -20"

echo
echo "## key attributes in the final Access-Accept (EAP MSK -> MS-MPPE keys):"
runs "grep -aE 'User-Name|EAP-Message|Message-Authenticator|MS-MPPE-Recv-Key|MS-MPPE-Send-Key|EAP-Session-Id|Access-Accept' $TMP/radiusd.log | tail -25"

echo
echo "## hostapd turning the RADIUS MSK into the PMK for the 4-way handshake:"
runs "grep -aE 'MPPE|PMK|RADIUS.*Access-Accept|Received RADIUS packet|EAP-Success|authorizing port|WPA: .*PTK entering' $TMP/hostapd-radius.log | head -18"
} >> "$RESDIR/auth-radius.txt" 2>&1

wpa_cli -i wlan1 terminate >/dev/null 2>&1
[ -f "$TMP/hostapd-radius.pid" ] && kill "$(cat "$TMP/hostapd-radius.pid")" 2>/dev/null
pkill -x freeradius >/dev/null 2>&1
pkill -x wpa_supplicant >/dev/null 2>&1
echo "[auth-radius: done -> results/auth-radius.txt]" >&2
