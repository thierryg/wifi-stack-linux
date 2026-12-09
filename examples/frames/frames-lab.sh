#!/bin/sh
# frames-guest.sh - runs INSIDE the lab VM (vng + mac80211_hwsim).
# Brings up a WPA3-SAE hostapd AP and a wpa_supplicant station on virtual
# radios, captures the air on a monitor radio, generates traffic, and decodes
# representative frames with tshark. Outputs under /work/out.
# SPDX-License-Identifier: BSD-3-Clause
set -u
OUT=/work/out
mkdir -p "$OUT"
log() { echo "[frames] $*"; }

export PATH="/usr/sbin:/usr/bin:/sbin:/bin:$PATH"
SSID=lab-wpa3
PASS=lab-pass-12345
CH=6

log "kernel $(uname -r)"
modprobe mac80211_hwsim radios=3 2>&1 || true
sleep 1
iw dev > "$OUT/iw-dev-initial.txt" 2>&1
# phy0=AP wlan0, phy1=STA wlan1, phy2=monitor wlan2

# --- monitor radio -----------------------------------------------------------
ip link set wlan2 down
iw dev wlan2 set type monitor
ip link set wlan2 up
iw dev wlan2 set channel "$CH" 2>&1 || iw dev wlan2 set freq 2437 2>&1
log "monitor wlan2 on ch $CH"

# --- station in its own netns ------------------------------------------------
ip netns add sta
iw phy phy1 set netns name sta
ip -n sta link set lo up

# --- hostapd (AP, WPA3-SAE, PMF required, HT/WMM for QoS) ---------------------
cat > /tmp/hostapd.conf <<EOF
interface=wlan0
driver=nl80211
ssid=$SSID
hw_mode=g
channel=$CH
ieee80211n=1
wmm_enabled=1
auth_algs=1
wpa=2
wpa_key_mgmt=SAE
rsn_pairwise=CCMP
ieee80211w=2
sae_pwe=2
wpa_passphrase=$PASS
sae_password=$PASS
EOF

# --- wpa_supplicant (STA, SAE) ----------------------------------------------
cat > /tmp/wpa_sta.conf <<EOF
ctrl_interface=/var/run/wpa_supplicant_sta
sae_pwe=2
network={
    ssid="$SSID"
    key_mgmt=SAE
    ieee80211w=2
    sae_password="$PASS"
}
EOF

# --- start capture BEFORE the AP, so we see beacons/probe/auth/assoc/eapol ---
( dumpcap -i wlan2 -w "$OUT/frames.pcapng" >/dev/null 2>&1 \
  || tshark -i wlan2 -w "$OUT/frames.pcapng" >/dev/null 2>&1 \
  || tcpdump -i wlan2 -w "$OUT/frames.pcap" -s0 >/dev/null 2>&1 ) &
CAPPID=$!
sleep 2

log "starting hostapd"
hostapd -B -t -f "$OUT/hostapd.log" /tmp/hostapd.conf 2>&1
sleep 3
iw dev wlan0 info > "$OUT/ap-info.txt" 2>&1

log "starting wpa_supplicant (STA)"
ip netns exec sta wpa_supplicant -B -i wlan1 -c /tmp/wpa_sta.conf \
    -f "$OUT/wpa_sta.log" 2>&1
# wait for connection
ok=0
for i in $(seq 1 30); do
    st=$(ip netns exec sta wpa_cli -i wlan1 -p /var/run/wpa_supplicant_sta \
         status 2>/dev/null | grep -E '^wpa_state=' || true)
    echo "t=$i $st" >> "$OUT/connect-poll.txt"
    case "$st" in *COMPLETED*) ok=1; break;; esac
    sleep 1
done
log "connect ok=$ok"
ip netns exec sta wpa_cli -i wlan1 -p /var/run/wpa_supplicant_sta status \
    > "$OUT/sta-status.txt" 2>&1

# --- addresses + traffic (QoS data) -----------------------------------------
ip addr add 10.0.0.1/24 dev wlan0 2>/dev/null
ip -n sta addr add 10.0.0.2/24 dev wlan1 2>/dev/null
ip -n sta link set wlan1 up 2>/dev/null
sleep 1
# ping with a QoS/DSCP marking to exercise a voice TID
ip netns exec sta ping -c 5 -Q 0xb8 10.0.0.1 > "$OUT/ping.txt" 2>&1 || true
sleep 1

# --- a controlled deauth (AP deauthenticates the STA) -----------------------
STAMAC=$(ip -n sta link show wlan1 | awk '/ether/{print $2}')
log "deauth $STAMAC"
hostapd_cli -i wlan0 deauthenticate "$STAMAC" > "$OUT/deauth.txt" 2>&1 || true
sleep 2

# --- stop capture ------------------------------------------------------------
kill "$CAPPID" 2>/dev/null
sleep 1
sync
CAP="$OUT/frames.pcapng"; [ -f "$CAP" ] || CAP="$OUT/frames.pcap"
log "capture file: $CAP ($(wc -c < "$CAP" 2>/dev/null) bytes)"

# --- decode representative frames -------------------------------------------
tshark -r "$CAP" -q -z io,phs > "$OUT/frames-protocol-hierarchy.txt" 2>&1

# summary line per frame
tshark -r "$CAP" -T fields -e frame.number -e wlan.fc.type_subtype \
  -e wlan.sa -e wlan.da -e wlan.ssid -e wlan.fixed.reason_code \
  -e wlan.fixed.auth.alg -e wlan_rsna_eapol.keydes.msgnr \
  -E header=y > "$OUT/frames-summary.txt" 2>&1

# full verbose decode: first matching frame (or all, for auth/eapol)
one() { # $1=outfile $2=display-filter
  tshark -r "$CAP" -Y "$2" -V 2>/dev/null \
    | awk 'BEGIN{c=0} /^Frame [0-9]+:/{c++; if(c==2) exit} {print}' > "$OUT/$1"
}
all() { tshark -r "$CAP" -Y "$2" -V 2>/dev/null > "$OUT/$1"; }
one  frame-beacon.txt      'wlan.fc.type_subtype==0x08'
one  frame-probe-req.txt   'wlan.fc.type_subtype==0x04'
one  frame-probe-resp.txt  'wlan.fc.type_subtype==0x05'
all  frame-auth-sae.txt    'wlan.fc.type_subtype==0x0b'
one  frame-assoc-req.txt   'wlan.fc.type_subtype==0x00'
one  frame-assoc-resp.txt  'wlan.fc.type_subtype==0x01'
all  frame-eapol-4way.txt  'eapol'
one  frame-qos-data.txt    'wlan.fc.type_subtype==0x28'
one  frame-action.txt      'wlan.fc.type_subtype==0x0d'
one  frame-deauth.txt      'wlan.fc.type_subtype==0x0c'

# a curated, small sample pcapng: all non-beacons + the first 3 beacons
tshark -r "$CAP" -Y '(wlan.fc.type_subtype!=0x08) or (frame.number<=3)' \
    -w "$OUT/frames-sample.pcapng" 2>/dev/null

log "done; listing out"
ls -la "$OUT" >> "$OUT/frames-summary.txt"
