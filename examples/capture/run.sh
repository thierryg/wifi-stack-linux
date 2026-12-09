#!/bin/sh
# run.sh - capture, decode and replay 802.11 on mac80211_hwsim virtual radios.
# Entry point for lab/run-all.sh (make lab EX="capture"). One VM boot:
#   phy0/wlan0 = WPA2 AP (hostapd)      phy1/wlan1 = station (wpa_supplicant)
#   phy2 -> mon0 = capture + injection  phy3 -> mon1 = replay observer
# All four radios share one software medium; the two monitors sit on channel 6.
#
# It drives the full chain of Chapters 17 and 20: put a radio in monitor mode,
# capture a session (beacons, probe, auth, assoc, the 4-way handshake, a forced
# deauth) with tcpdump AND dumpcap, decode it with tshark (-V, -T fields,
# -z expert/io), carve the handshake, then REPLAY the capture with tcpreplay and
# with scapy onto a second radio and capture the result.
#
# Writes results/capture-*.txt, results/replay-*.txt and a trimmed sample
# results/samples/lab-wifi.pcapng. Virtual radios ONLY - never real RF.
# SPDX-License-Identifier: BSD-3-Clause
set -u
# shellcheck source=/dev/null
WIFI_RADIOS=4 . lab/wifi-env.sh

HERE=examples/capture
TMP=/tmp/wifi
PCAP=$TMP/lab-wifi.pcap           # tcpdump: classic pcap, DLT radiotap (127)
PNG=$TMP/lab-wifi.pcapng          # dumpcap: pcapng
RPNG=$TMP/replay-seen.pcapng      # what mon1 hears during replay
RESDIR=results
mkdir -p "$RESDIR/samples"

# ---------------------------------------------------------------------------
# Phase 1 - monitor interfaces and a captured session  -> capture-session.txt
# ---------------------------------------------------------------------------
{
echo "## two monitor vifs on their own radios, both tuned to channel 6"
wifi_monitor phy2 mon0
wifi_monitor phy3 mon1
# the auto-created managed wlan2/wlan3 hold those PHYs; down them so the
# monitor vifs can own the radio and be tuned to the AP's channel
run ip link set wlan2 down
run ip link set wlan3 down
run iw dev mon0 set channel 6
run iw dev mon1 set channel 6
run iw dev mon0 info

echo
echo "## start a WPA2 AP on wlan0 with a control interface (for hostapd_cli)"
# started directly (not via wifi_ap) so hostapd_cli can issue an AP-side deauth
cat > "$TMP/ap.conf" <<EOF
interface=wlan0
driver=nl80211
ssid=lab-cap
hw_mode=g
channel=6
ieee80211n=1
ctrl_interface=/run/hostapd
wpa=2
wpa_key_mgmt=WPA-PSK
rsn_pairwise=CCMP
wpa_passphrase=$WIFI_PSK
EOF
mkdir -p /run/hostapd
hostapd -B -P "$TMP/ap.pid" "$TMP/ap.conf" >"$TMP/ap.log" 2>&1
_i=0
until grep -q AP-ENABLED "$TMP/ap.log" 2>/dev/null; do
    _i=$((_i + 1)); [ "$_i" -gt 100 ] && break; sleep 0.1
done
runs "hostapd_cli -i wlan0 -p /run/hostapd status | grep -E 'state|channel|ssid'"

echo
echo "## start the capture (tcpdump -> pcap, dumpcap -> pcapng) on mon0"
# tcpdump (classic pcap) and dumpcap (pcapng) sniff the same monitor vif
tcpdump -i mon0 -nn -s0 -U -w "$PCAP" >"$TMP/tcpdump.log" 2>&1 &
td=$!
dumpcap -i mon0 -q -w "$PNG" >"$TMP/dumpcap.log" 2>&1 &
dc=$!
sleep 1.5                      # record a few beacons before the station joins

echo "## station associates (Open-System auth, assoc, WPA2 4-way handshake)"
wifi_sta wpa2 wlan1 lab-cap
sleep 1
sta=$(iw dev wlan1 info | awk '/addr/{print $2; exit}')
echo "[station MAC: $sta]"

echo
echo "## a scan from the station (probe request / probe response)"
iw dev wlan1 scan >/dev/null 2>&1 || true
sleep 1

echo "## AP-side deauth with hostapd_cli: forces a fresh 4-way handshake"
run hostapd_cli -i wlan0 -p /run/hostapd deauthenticate "$sta"
_wifi_wait "re-association" 150 \
    sh -c "wpa_cli -i wlan1 status 2>/dev/null | grep -q wpa_state=COMPLETED" || true
sleep 1

# a few data frames over the encrypted link (no route; the attempt is enough)
ping -c2 -W1 192.0.2.1 >/dev/null 2>&1 || true
sleep 1
kill "$td" "$dc" 2>/dev/null
wait "$td" "$dc" 2>/dev/null

echo
echo "## capinfos: what tcpdump recorded (DLT, count, duration, link type)"
run capinfos -c -s -d -u -E "$PCAP"
echo "## dumpcap wrote pcapng (ring buffers add -b files:N -b filesize:K)"
run capinfos -c -t "$PNG"

echo
echo "## injection self-test: aireplay-ng --test on mon0 against the live AP"
run timeout 15 aireplay-ng --test mon0
} > "$RESDIR/capture-session.txt" 2>&1
echo "capture-session.txt done" >&2

# a <=200 KB sample for the repo: a slice around the first handshake, as pcapng
editcap -r "$PCAP" "$TMP/sample.pcapng" 1-90 >/dev/null 2>&1 \
    || editcap "$PCAP" "$TMP/sample.pcapng" >/dev/null 2>&1
cp "$TMP/sample.pcapng" "$RESDIR/samples/lab-wifi.pcapng"

# Stop the live AP and station now. Decode works on the saved files, and the
# replay phases should observe ONLY what we inject - not live beacons.
[ -f "$TMP/ap.pid" ] && kill "$(cat "$TMP/ap.pid")" 2>/dev/null
wifi_stop
sleep 1

# ---------------------------------------------------------------------------
# Phase 2 - decode and analyse the capture            -> capture-decode.txt
# ---------------------------------------------------------------------------
{
echo "## frame-type census (tshark -T fields): subtype, src, dst, signal"
runs "tshark -r '$PCAP' -Y 'wlan.fc.type_subtype' \
-T fields -e frame.number -e wlan.fc.type_subtype -e wlan.sa -e wlan.da \
-e radiotap.dbm_antsignal 2>/dev/null | head -20"

echo
echo "## counts per management subtype"
runs "tshark -r '$PCAP' -T fields -e wlan.fc.type_subtype 2>/dev/null \
| sort | uniq -c | sort -rn | head"

echo
echo "## one beacon, fully dissected (radiotap + MAC header + IEs)"
runs "tshark -r '$PCAP' -Y 'wlan.fc.type_subtype==0x0008' -c1 -V 2>/dev/null \
| sed -n '1,60p'"

echo
echo "## the 4-way handshake: EAPOL-Key message numbers in order"
runs "tshark -r '$PCAP' -Y eapol \
-T fields -e frame.number -e wlan.sa -e wlan.da \
-e wlan_rsna_eapol.keydes.msgnr -e eapol.type 2>/dev/null"

echo
echo "## deauthentication frames and their reason codes"
runs "tshark -r '$PCAP' -Y 'wlan.fc.type_subtype==0x000c' \
-T fields -e frame.number -e wlan.sa -e wlan.da -e wlan.fixed.reason_code \
2>/dev/null"

echo
echo "## SSIDs seen in beacons / probe responses"
runs "tshark -r '$PCAP' -Y 'wlan.fc.type_subtype==0x0008||wlan.fc.type_subtype==0x0005' \
-T fields -e wlan.ssid 2>/dev/null | sort -u | head"

echo
echo "## expert info (malformed, retransmits, protocol notes)"
runs "tshark -r '$PCAP' -q -z expert 2>/dev/null | head -20"

echo
echo "## I/O statistics: frames per second"
runs "tshark -r '$PCAP' -q -z io,stat,1 2>/dev/null | head -20"

echo
echo "## editcap / mergecap / reordercap / text2pcap round-trip"
run editcap -F pcapng "$PCAP" "$TMP/conv.pcapng"
run mergecap -w "$TMP/merged.pcapng" "$TMP/conv.pcapng" "$PNG"
run reordercap "$TMP/merged.pcapng" "$TMP/reordered.pcapng"
runs "tshark -r '$PCAP' -x 2>/dev/null | head -4 \
| text2pcap -q - '$TMP/fromhex.pcap' 2>&1 | head -3; \
capinfos -c '$TMP/fromhex.pcap' 2>/dev/null | head -3"
} > "$RESDIR/capture-decode.txt" 2>&1
echo "capture-decode.txt done" >&2

# ---------------------------------------------------------------------------
# Phase 3a - replay with tcpreplay                    -> replay-tcpreplay.txt
# ---------------------------------------------------------------------------
{
echo "## carve just the management frames to replay (beacons+deauth)"
run editcap -F pcap "$PCAP" "$TMP/mgmt.pcap"
runs "tshark -r '$PCAP' -Y \
'wlan.fc.type==0' -w '$TMP/mgmt.pcap' 2>/dev/null; \
capinfos -c '$TMP/mgmt.pcap' 2>/dev/null | head -3"

echo
echo "## observe on mon1 while tcpreplay re-sends the frames out mon0"
echo "## (the live AP is stopped, so mon1 hears only what tcpreplay injects)"
dumpcap -i mon1 -q -w "$RPNG" -a duration:6 >"$TMP/obs.log" 2>&1 &
ob=$!
sleep 1
if command -v tcpreplay >/dev/null 2>&1; then
    run tcpreplay -i mon0 --topspeed "$TMP/mgmt.pcap"
else
    echo "[tcpreplay not in image - skipping, see scapy replay below]"
fi
wait "$ob" 2>/dev/null
echo
echo "## frames mon1 heard during the tcpreplay window"
echo "## (0 confirms tcpreplay cannot inject a DLT-127 radiotap capture;"
echo "##  use the scapy path below, or aireplay-ng, for 802.11 replay)"
runs "tshark -r '$RPNG' -T fields -e wlan.fc.type_subtype -e wlan.sa 2>/dev/null \
| sort | uniq -c | sort -rn | head; echo '[frames seen: '\$(tshark -r '$RPNG' \
2>/dev/null | wc -l)']'"
} > "$RESDIR/replay-tcpreplay.txt" 2>&1
echo "replay-tcpreplay.txt done" >&2

# ---------------------------------------------------------------------------
# Phase 3b - replay and forge with scapy              -> replay-scapy.txt
# ---------------------------------------------------------------------------
{
echo "## scapy replay: read the pcap, re-inject management frames on mon0"
dumpcap -i mon1 -q -w "$TMP/scapy-seen.pcapng" -a duration:8 \
    >"$TMP/sobs.log" 2>&1 &
ob=$!
sleep 1
run python3 -I "$HERE/replay-scapy.py" "$PCAP" mon0 20
echo
echo "## scapy forge: a fresh beacon and a deauth, injected on mon0"
run python3 -I "$HERE/inject-scapy.py" mon0
wait "$ob" 2>/dev/null
echo
echo "## frames mon1 heard from scapy (the live AP is stopped, so these are"
echo "## exactly the replayed frames + the forged lab-forged beacon/deauth)"
runs "tshark -r '$TMP/scapy-seen.pcapng' \
-T fields -e wlan.fc.type_subtype -e wlan.ssid 2>/dev/null \
| sort | uniq -c | sort -rn | head"
} > "$RESDIR/replay-scapy.txt" 2>&1
echo "replay-scapy.txt done" >&2

[ -f "$TMP/ap.pid" ] && kill "$(cat "$TMP/ap.pid")" 2>/dev/null
wifi_stop
echo "## all capture/replay phases complete"
