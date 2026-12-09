#!/bin/sh
# auth-wps.sh - Wi-Fi Protected Setup (WPS / Wi-Fi Simple Configuration) on
# mac80211_hwsim virtual radios. A standalone helper (not part of "make lab",
# which runs examples/auth/run.sh). Stream the tree into the lab container and
# run it in the VM:
#   tar cf - lab examples | docker run --rm -i --name wifi-auth-wps \
#     --device /dev/kvm lab/wifi:7.3 sh -c \
#     'tar xf - && lab/vm.sh "sh examples/auth/auth-wps.sh"; tar cf - results' \
#     | tar xf -
#
#   phy0/wlan0 = WPS-enabled AP / registrar (hostapd, eap_server=1, wps_state=2)
#   phy1/wlan1 = enrollee station (wpa_supplicant)
#
# It shows (1) the WPS Information Element an AP advertises in beacons/probe
# responses, decoded from a scan, and (2) a WPS-PBC (push-button) enrollment:
# the EAP-WSC M1..M8 registration-protocol exchange in the -dd logs and the
# credential (SSID + PSK) provisioned to the station, which then associates.
#
# This is the LEGITIMATE onboarding path, never an attack: no PIN brute force,
# no reaver/bully/pixiewps (those are Chapter 18, against their own lab AP).
# Virtual radios only. The PSK here is a lab test value.
# SPDX-License-Identifier: BSD-3-Clause
set -u
# shellcheck source=/dev/null
WIFI_RADIOS=2 . lab/wifi-env.sh

TMP=/tmp/wifi
RESDIR=results
mkdir -p "$RESDIR" "$TMP"
AP=wlan0
STA=wlan1

# --- a WPS-enabled WPA2 AP ---------------------------------------------------
cat > "$TMP/hostapd-wps.conf" <<EOF
interface=$AP
driver=nl80211
ctrl_interface=/var/run/hostapd
ssid=lab-wps
hw_mode=g
channel=6
ieee80211n=1
wpa=2
wpa_key_mgmt=WPA-PSK
rsn_pairwise=CCMP
wpa_passphrase=$WIFI_PSK
# --- WPS / Wi-Fi Simple Configuration ---
eap_server=1
wps_state=2
ap_setup_locked=1
config_methods=label virtual_display virtual_push_button keypad
device_name=Lab-WPS-AP
manufacturer=wifi-stack-linux
model_name=hwsim-ap
model_number=1
serial_number=0001
device_type=6-0050F204-1
uuid=12345678-9abc-def0-1234-56789abcdef0
EOF

hostapd -dd -B -P "$TMP/hostapd-wps.pid" -f "$TMP/hostapd-wps.log" \
    "$TMP/hostapd-wps.conf" >/dev/null 2>&1
_wifi_wait "WPS AP" 200 \
    sh -c "hostapd_cli -i $AP status 2>/dev/null | grep -q state=ENABLED"

# a station supplicant with no stored network - WPS will provision one
cat > "$TMP/wpas-wps.conf" <<EOF
ctrl_interface=/run/wpa_supplicant
update_config=1
EOF
wpa_supplicant -dd -B -i "$STA" -c "$TMP/wpas-wps.conf" \
    -P "$TMP/wpas-wps.pid" -f "$TMP/wpas-wps.log" >/dev/null 2>&1
_wifi_wait "supplicant ctrl" 100 sh -c "wpa_cli -i $STA ping 2>/dev/null | grep -q PONG"

# ---------------------------------------------------------------------------
# Part 1 - the WPS Information Element in a scan            -> auth-wps-scan.txt
# ---------------------------------------------------------------------------
{
echo "## hostapd WPS configuration (what the AP advertises):"
runs "grep -E 'wps_state|config_methods|eap_server|device_name|uuid|ap_setup_locked' $TMP/hostapd-wps.conf"
echo
echo "## the WPS IE as iw decodes it from the AP's beacon/probe response"
echo "## (WFA OUI 00:50:F2 type 0x04; note Version, WPS State, Config methods):"
iw dev "$STA" scan 2>/dev/null >/dev/null
runs "iw dev $STA scan 2>/dev/null | sed -n '/SSID: lab-wps/,/^BSS /p' | grep -iE 'SSID|WPS|Version|Wi-Fi Protected Setup State|Selected Registrar|Device Password|Config methods|Manufacturer|Model|Device name|RF Bands|UUID' | head -25"
echo
echo "## wpa_supplicant also flags WPS-capable BSSes in scan_results:"
runs "wpa_cli -i $STA scan_results 2>/dev/null | grep -iE 'bssid|lab-wps'"
} > "$RESDIR/auth-wps-scan.txt" 2>&1
echo "auth-wps-scan.txt done" >&2

# ---------------------------------------------------------------------------
# Part 2 - a WPS-PBC push-button enrollment                 -> auth-wps-pbc.txt
# ---------------------------------------------------------------------------
{
echo "## WPS-PBC: push the (virtual) button on BOTH ends inside the 120 s"
echo "## walk-time window. Device Password ID = PushButton (0x0004); no PIN."
echo
echo "## 1. arm PBC on the AP (registrar):"
run hostapd_cli -i "$AP" wps_pbc
echo "## 2. press the button on the station (enrollee):"
run wpa_cli -i "$STA" wps_pbc

# wait for enrollment + association (or time out and report what happened)
if _wifi_wait "WPS enrollment" 300 \
        sh -c "wpa_cli -i $STA status 2>/dev/null | grep -q wpa_state=COMPLETED"; then
    echo "[WPS-PBC: enrollment completed, station associated]"
else
    echo "[WPS-PBC: did not reach COMPLETED on hwsim - showing the exchange]"
fi

echo
echo "## the EAP-WSC registration protocol on the AP (hostapd -dd):"
echo "## EAP expanded type, vendor WFA (0x00372A), SimpleConfig (0x01); M1..M8:"
runs "grep -aE 'WPS: (Received|Building) (M[1-8]|WSC_|Credential)|Enrollee|Registrar|WPS-PBC|WPS-SUCCESS|CTRL-EVENT-EAP|Config Methods|Device Password' $TMP/hostapd-wps.log | head -28"
echo
echo "## the enrollee side (wpa_supplicant -dd): M1..M8 + the credential:"
runs "grep -aE 'WPS: (Received|Building|Sending) M[1-8]|WPS: Process|Credential|WPS-SUCCESS|WPS-CRED-RECEIVED|CTRL-EVENT-EAP|CTRL-EVENT-CONNECTED|Network configuration' $TMP/wpas-wps.log | head -28"
echo
echo "## result: the provisioned network and the negotiated key_mgmt"
runs "wpa_cli -i $STA status | grep -E 'wpa_state|ssid|key_mgmt|pairwise'"
runs "wpa_cli -i $STA list_networks"
} > "$RESDIR/auth-wps-pbc.txt" 2>&1
echo "auth-wps-pbc.txt done" >&2

wpa_cli -i "$STA" terminate >/dev/null 2>&1
[ -f "$TMP/hostapd-wps.pid" ] && kill "$(cat "$TMP/hostapd-wps.pid")" 2>/dev/null
pkill -x wpa_supplicant >/dev/null 2>&1
echo "[auth-wps: done -> results/auth-wps-scan.txt, auth-wps-pbc.txt]" >&2
