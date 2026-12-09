#!/bin/sh
# crypto-handshake.sh - capture the crypto-relevant lines of the WPA2 4-way
# handshake and the WPA3-SAE commit/confirm exchange from wpa_supplicant's own
# debug log (-dd). This shows WHERE the derivations happen in user space; it does
# NOT print any real key material (only lab-only labpass123 is involved).
# Runs inside the lab VM on mac80211_hwsim radios.
#   lab/vm.sh "sh examples/crypto/crypto-handshake.sh" > results/crypto-handshake.txt
# SPDX-License-Identifier: BSD-3-Clause
set -u
# shellcheck source=/dev/null
. lab/wifi-env.sh

AP=wlan0
STA=wlan1
PSK=$WIFI_PSK
mkdir -p /var/run/hostapd

# run_dbg MODE: start an AP for MODE, run a FOREGROUND wpa_supplicant -dd for a
# few seconds, then grep the handshake/SAE crypto lines out of its log.
run_dbg() {
    _mode=$1 _ssid=$2
    printf '\n============== %s debug (wpa_supplicant -dd) ==============\n' \
        "$_mode"
    _hap=/tmp/wifi/hap-$_mode.conf
    {
        echo "interface=$AP"; echo "driver=nl80211"; echo "ssid=$_ssid"
        echo "hw_mode=g"; echo "channel=6"; echo "ieee80211n=1"
        echo "ctrl_interface=/var/run/hostapd"; echo "wpa=2"
        if [ "$_mode" = sae ]; then
            echo "wpa_key_mgmt=SAE"; echo "ieee80211w=2"; echo "sae_pwe=1"
            echo "rsn_pairwise=CCMP"; echo "sae_password=$PSK"
        else
            echo "wpa_key_mgmt=WPA-PSK"; echo "rsn_pairwise=CCMP"
            echo "wpa_passphrase=$PSK"; echo "ieee80211w=1"
        fi
    } > "$_hap"
    hostapd -B -P "/tmp/wifi/hap-$_mode.pid" "$_hap" \
        > "/tmp/wifi/hap-$_mode.log" 2>&1
    _wifi_wait "hostapd $_mode" 100 \
        sh -c "grep -q 'AP-ENABLED' /tmp/wifi/hap-$_mode.log" \
        || { echo "[AP failed]"; pkill -x hostapd 2>/dev/null; return 0; }

    _wpas=/tmp/wifi/wpas-$_mode.conf
    {
        echo "ctrl_interface=/run/wpa_supplicant"
        [ "$_mode" = sae ] && echo "sae_pwe=1"   # global option, H2E only
        echo "network={"; echo "        ssid=\"$_ssid\""
        if [ "$_mode" = sae ]; then
            echo "        key_mgmt=SAE"; echo "        psk=\"$PSK\""
            echo "        ieee80211w=2"
        else
            echo "        key_mgmt=WPA-PSK"; echo "        psk=\"$PSK\""
            echo "        ieee80211w=1"
        fi
        echo "}"
    } > "$_wpas"

    # Foreground, time-boxed, verbose. The log is what we mine.
    timeout 12 wpa_supplicant -dd -i "$STA" -c "$_wpas" \
        > "/tmp/wifi/wpas-$_mode-dd.log" 2>&1 || true

    _log=/tmp/wifi/wpas-$_mode-dd.log
    if [ "$_mode" = sae ]; then
        echo "-- SAE commit/confirm + PMK derivation (crypto lines) --"
        pat='SAE: (Group|Selected|Our group|Commit|Confirm|Set own|Peer|Derive)'
        pat="$pat|SAE commit|SAE confirm|Peer commit|anti-clogging|PMKSA from SAE"
        pat="$pat|SME: Trying.*SAE|using group|Request to initiate SAE"
        grep -iE "$pat" "$_log" | sed 's/^[^:]*: //' | head -24
    else
        echo "-- EAPOL-Key 4-way handshake (crypto lines) --"
        pat='WPA: (RX message|Sending EAPOL|Installing|Key negotiation)'
        pat="$pat|WPA: (PTK|GTK|Pairwise|Group Key|Renewed)"
        pat="$pat|State: .*GROUP_HANDSHAKE|PMKID|cipher=|key_mgmt="
        grep -iE "$pat" "$_log" | sed 's/^[^:]*: //' | head -28
    fi

    wpa_cli -i "$STA" terminate >/dev/null 2>&1
    pkill -x wpa_supplicant 2>/dev/null
    pkill -x hostapd 2>/dev/null
    _wifi_wait "AP down" 30 sh -c "! pgrep -x hostapd >/dev/null" || true
}

echo "## lab-only passphrase labpass123; no real session key is printed."
run_dbg wpa2 lab-wpa2
run_dbg sae  lab-wpa3
wifi_stop
