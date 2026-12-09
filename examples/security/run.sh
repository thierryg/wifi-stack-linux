#!/bin/sh
# examples/security/run.sh -- defensive Wi-Fi security-tooling demonstration,
# run ONLY against the lab's own mac80211_hwsim virtual radios (Chapters 18-19).
#
# It is NOT a weapon and NOT run against any real network. It stands up a WPA2
# access point *we own*, with a passphrase *we set* (labpass123), then shows what
# each defender/auditor tool produces and how the attack is detected:
#   * airodump-ng capturing beacons + our own 4-way handshake
#   * aircrack-ng recovering the passphrase we chose (own target) from a wordlist
#   * aireplay-ng deauth of our own AP, and a tcpdump detector catching it
#   * a rogue-AP / evil-twin beacon on a second virtual radio, seen in a scan
#   * aireplay injection test + macchanger MAC spoofing + wash WPS enumeration
#   * tool versions, and an honest list of what is NOT run in the lab
#
# Sourced environment: lab/wifi-env.sh (loads hwsim, helpers wifi_ap/wifi_sta/
# wifi_monitor/run/runs). Invoked as:  lab/vm.sh "sh examples/security/run.sh"
# with results/ as the current directory's subdir (see lab/run-all.sh).
# SPDX-License-Identifier: BSD-3-Clause
set -u

WIFI_RADIOS=4
export WIFI_RADIOS
# shellcheck disable=SC1091
. lab/wifi-env.sh

R=results
mkdir -p "$R"
SSID=lab-wpa2
CH=6
MON=mon0
CAP=/tmp/wifi/cap
WORDS=/tmp/wifi/words.txt

# a tiny wordlist containing the passphrase WE set on our OWN lab AP, so the
# "crack" succeeds against our own target only (never a dictionary for real use)
printf '%s\n' password 12345678 letmein123 "$WIFI_PSK" hunter2 adminadmin \
    > "$WORDS"

iface_mac() { iw dev "$1" info 2>/dev/null | awk '/addr/{print $2; exit}'; }

# -------------------------------------------------------------------- versions
{
    echo "== Wi-Fi security tool versions (lab/wifi:7.3) =="
    echo
    run iw --version
    aircrack-ng --help 2>&1 | sed -n '2,3p'
    airodump-ng --help 2>&1 | grep -i airodump-ng | head -1
    aireplay-ng --help 2>&1 | grep -i aireplay-ng | head -1
    run hcxdumptool --version
    run hcxpcapngtool --version
    mdk4 2>&1 | sed -n '1p'
    reaver 2>&1 | grep -i 'Reaver v' | head -1
    wash 2>&1 | grep -i 'Wash v' | head -1
    pixiewps 2>&1 | grep -i 'Pixiewps' | head -1
    run macchanger --version
    bettercap -version 2>&1 | head -1
} > "$R/security-versions.txt" 2>&1

# ------------------------------------------------------- capture + offline crack
{
    echo "== Capture a 4-way handshake from our OWN AP, then crack our OWN PSK =="
    echo "   (WPA2-PSK, passphrase set by us: $WIFI_PSK)"
    echo
    wifi_ap wpa2 wlan0 "$SSID" "$CH"
    AP=$(iface_mac wlan0)
    echo "[AP BSSID = $AP, SSID = $SSID, channel $CH]"
    # monitor on the AP's own phy: it inherits the AP's locked channel ($CH),
    # which avoids the "set channel: busy" conflict a separate phy hits here.
    wifi_monitor phy0 "$MON"
    run iw dev "$MON" info
    echo
    echo "$ airodump-ng -c $CH --bssid $AP -w cap $MON   (background, 25s)"
    timeout 25 airodump-ng -c "$CH" --bssid "$AP" -w "$CAP" \
        --output-format pcap,csv "$MON" >/tmp/wifi/airodump.log 2>&1 &
    _ad=$!
    sleep 2
    wifi_sta wpa2 wlan1 "$SSID"          # fresh handshake while airodump records
    STA=$(iface_mac wlan1)
    echo "[STA = $STA associated -> handshake should be on the air]"
    sleep 2
    echo "$ aireplay-ng -0 3 -a $AP -c $STA $MON   (deauth to force re-handshake)"
    timeout 15 aireplay-ng -0 3 --ignore-negative-one -a "$AP" -c "$STA" "$MON" 2>&1 \
        | sed -n '1,6p'
    wait "$_ad" 2>/dev/null
    echo
    echo "-- captured files --"
    ls -1 "$CAP"-* 2>/dev/null
    echo
    echo "$ aircrack-ng ${CAP}-01.cap   (does the capture contain a handshake?)"
    aircrack-ng "${CAP}-01.cap" 2>&1 | sed -n '1,12p'
    echo
    echo "$ aircrack-ng -w words.txt -b $AP ${CAP}-01.cap   (crack OUR OWN PSK)"
    aircrack-ng -w "$WORDS" -b "$AP" "${CAP}-01.cap" 2>&1 \
        | grep -iE 'KEY FOUND|handshake|passphrase|Tested|not' | head -8
    echo
    echo "NOTE: SAE (WPA3) would defeat this - a captured SAE exchange is not"
    echo "      offline-crackable (see Chapter 18.10.6)."
} > "$R/security-capture-crack.txt" 2>&1

# ------------------------------------------------------------- deauth detection
{
    echo "== Deauth of our OWN AP, and a monitor-mode detector catching it =="
    echo "   (mirrors examples/shell/wifi-ids.sh deauth-flood signature)"
    echo
    AP=$(iface_mac wlan0)
    echo "$ tcpdump -e -i $MON 'type mgt subtype deauth'   (5s window)"
    timeout 6 tcpdump -l -e -i "$MON" 'type mgt subtype deauth' \
        >/tmp/wifi/deauth.txt 2>/dev/null &
    _td=$!
    sleep 1
    echo "$ aireplay-ng -0 20 -a $AP $MON   (deauth burst against OUR AP)"
    timeout 10 aireplay-ng -0 20 --ignore-negative-one -a "$AP" "$MON" 2>&1 | sed -n '1,4p'
    wait "$_td" 2>/dev/null
    n=$(grep -c -i deauth /tmp/wifi/deauth.txt 2>/dev/null)
    [ -n "$n" ] || n=0
    echo
    echo "detector: observed $n deauthentication frames in ~5s"
    if [ "$n" -ge 10 ]; then
        echo "ALERT  HIGH  deauth-flood  $n frames/5s from $AP (threshold 10)"
    else
        echo "(below threshold in this run; the signature is >10/window)"
    fi
    echo
    echo "MITIGATION: 802.11w/PMF (ieee80211w=2) makes these frames rejected;"
    echo "            WPA3 and 6 GHz require PMF (Chapter 18.10.8, 12)."
} > "$R/security-deauth-detect.txt" 2>&1

# ------------------------------------------------------------ rogue AP / evil twin
{
    echo "== Rogue AP / evil twin on a second virtual radio =="
    echo "   (a second BSSID advertising the SAME SSID -> evil-twin signature)"
    echo "   (mirrors examples/python/wifi-monitor.py evil-twin detection)"
    echo
    AP=$(iface_mac wlan0)
    wifi_ap wpa2 wlan2 "$SSID" "$CH"     # same SSID, different BSSID = evil twin
    TWIN=$(iface_mac wlan2)
    echo "[legit BSSID = $AP ; rogue/twin BSSID = $TWIN ; both SSID '$SSID']"
    echo
    echo "$ iw dev wlan1 scan | grep BSSID/SSID for '$SSID'"
    iw dev wlan1 scan 2>/dev/null \
        | awk -v s="$SSID" '
            /^BSS /   {b=$2; sub(/\(.*/,"",b)}
            /SSID: /  {if ($2==s) print "  BSSID " b " -> SSID " $2}' \
        | sort -u
    cnt=$(iw dev wlan1 scan 2>/dev/null \
        | awk -v s="$SSID" '
            /^BSS /  {b=$2; sub(/\(.*/,"",b)}
            /SSID: / {if ($2==s) print b}' | sort -u | wc -l)
    echo
    echo "detector: $cnt distinct BSSIDs for SSID '$SSID'"
    [ "$cnt" -ge 2 ] && \
        echo "ALERT  HIGH  evil-twin  SSID '$SSID' on $cnt BSSIDs (expected 1)"
    echo
    echo "MITIGATION: OWE/PMF + a WIDS baseline (Chapter 18.4, 18.8)."
} > "$R/security-rogue-ap.txt" 2>&1

# --------------------------------------------------- injection / spoof / WPS recon
{
    echo "== Injection test, MAC spoofing, and WPS enumeration =="
    echo
    echo "$ aireplay-ng --test $MON   (can this (virtual) adapter inject?)"
    timeout 12 aireplay-ng -9 --ignore-negative-one "$MON" 2>&1 | sed -n '1,10p'
    echo
    echo "-- MAC spoofing with macchanger (on the monitor vif) --"
    before=$(iface_mac "$MON")
    ip link set "$MON" down 2>/dev/null
    run macchanger -r "$MON"
    ip link set "$MON" up 2>/dev/null
    after=$(iface_mac "$MON")
    echo "[MAC $before -> $after]"
    echo
    echo "-- WPS enumeration with wash (our APs have WPS disabled) --"
    echo "$ wash -i $MON   (5s)"
    timeout 6 wash -i "$MON" 2>&1 | sed -n '1,8p'
    echo "(no WPS APs expected: wifi_ap does not enable WPS. A full Reaver /"
    echo " Pixie-Dust run needs an AP with wps_state=1; described in 18.5/19.7,"
    echo " not executed here.)"
} > "$R/security-injection-wps.txt" 2>&1

# ---------------------------------------------------------------- not run (honest)
{
    echo "== Demonstrations NOT run in the lab, and why =="
    echo
    echo "hashcat (-m 22000/16800)      : not installed in lab image; aircrack-ng"
    echo "                                used instead for the offline crack."
    echo "kismet / wavemon / cowpatty   : not installed in lab image."
    echo "hcxdumptool PMKID crack       : capture shown; PMKID solicitation is"
    echo "                                AP/driver-dependent on hwsim - treat as"
    echo "                                described (18.10.5)."
    echo "Full WPS Pixie-Dust (reaver -K,: needs an AP with WPS enabled and a"
    echo "  pixiewps)                     vulnerable nonce RNG - not reproducible"
    echo "                                on hwsim; described in 18.5/19.7."
    echo "FragAttacks / Dragonblood     : upstream source test suites; need a"
    echo "  (dragondrain/time/slayer)     specific build + target. Not run; the"
    echo "                                CVEs they test are in 18.7/18.10."
    echo "eaphammer / hostapd-wpe       : need a RADIUS/cert enterprise setup;"
    echo "                                described in 18.6/19.6."
    echo "RF jamming / real injection   : need real radios/authorized target -"
    echo "                                NOT a lab/hwsim capability."
    echo
    echo "All of the above target real radios or external targets and are only"
    echo "DESCRIBED in the text; nothing here ran against any real network."
} > "$R/security-notrun.txt" 2>&1

wifi_stop
echo "security demos complete; see results/security-*.txt"
ls -1 "$R"/security-*.txt
