#!/bin/sh
# crypto-negotiated.sh - bring up hostapd APs with four security profiles
# (WPA2-CCMP, WPA3-SAE with Hash-to-Element, OWE, and PMF-required WPA2), connect
# a wpa_supplicant station to each, and SHOW the negotiated cryptography from both
# the station (iw dev ... link, wpa_cli status) and the AP (hostapd_cli status).
# All on mac80211_hwsim virtual radios; no real RF. Runs inside the lab VM.
#   lab/vm.sh "sh examples/crypto/crypto-negotiated.sh" > results/crypto-negotiated.txt
# SPDX-License-Identifier: BSD-3-Clause
set -u
# shellcheck source=/dev/null
. lab/wifi-env.sh

AP=wlan0            # hostapd runs here
STA=wlan1           # wpa_supplicant runs here
PSK=$WIFI_PSK       # lab-only passphrase (labpass123), never a real secret
mkdir -p /var/run/hostapd

# demo_mode MODE SSID: write configs, start AP+STA, print the negotiated crypto.
demo_mode() {
    _mode=$1 _ssid=$2
    _hap=/tmp/wifi/hap-$_mode.conf
    _wpas=/tmp/wifi/wpas-$_mode.conf
    printf '\n============== %s (SSID %s) ==============\n' "$_mode" "$_ssid"

    # --- hostapd (AP) config -------------------------------------------------
    {
        echo "interface=$AP"; echo "driver=nl80211"; echo "ssid=$_ssid"
        echo "hw_mode=g"; echo "channel=6"; echo "ieee80211n=1"
        echo "ctrl_interface=/var/run/hostapd"; echo "ctrl_interface_group=0"
        echo "wpa=2"
        case $_mode in
            wpa2-ccmp)
                echo "wpa_key_mgmt=WPA-PSK"; echo "rsn_pairwise=CCMP"
                echo "wpa_passphrase=$PSK"; echo "ieee80211w=1" ;;
            wpa3-sae-h2e)
                echo "wpa_key_mgmt=SAE"; echo "rsn_pairwise=CCMP"
                echo "ieee80211w=2"; echo "sae_pwe=1"      # 1 = H2E only
                echo "sae_password=$PSK" ;;
            owe)
                echo "wpa_key_mgmt=OWE"; echo "rsn_pairwise=CCMP"
                echo "ieee80211w=2" ;;
            wpa2-pmf-required)
                echo "wpa_key_mgmt=WPA-PSK-SHA256"; echo "rsn_pairwise=CCMP"
                echo "wpa_passphrase=$PSK"; echo "ieee80211w=2"
                echo "group_mgmt_cipher=AES-128-CMAC" ;;
        esac
    } > "$_hap"

    hostapd -B -P "/tmp/wifi/hap-$_mode.pid" "$_hap" \
        > "/tmp/wifi/hap-$_mode.log" 2>&1
    if ! _wifi_wait "hostapd $_mode" 100 \
            sh -c "grep -q 'AP-ENABLED' /tmp/wifi/hap-$_mode.log"; then
        echo "[AP failed to come up; see log]"; tail -6 "/tmp/wifi/hap-$_mode.log"
        pkill -x hostapd 2>/dev/null
        return 0
    fi

    # --- wpa_supplicant (station) config -------------------------------------
    {
        echo "ctrl_interface=/run/wpa_supplicant"
        # sae_pwe is a GLOBAL option in wpa_supplicant (1 = H2E only).
        [ "$_mode" = wpa3-sae-h2e ] && echo "sae_pwe=1"
        echo "network={"; echo "        ssid=\"$_ssid\""
        case $_mode in
            wpa2-ccmp)
                echo "        key_mgmt=WPA-PSK"; echo "        psk=\"$PSK\""
                echo "        ieee80211w=1" ;;
            wpa3-sae-h2e)
                echo "        key_mgmt=SAE"; echo "        psk=\"$PSK\""
                echo "        ieee80211w=2" ;;
            owe)
                echo "        key_mgmt=OWE"; echo "        ieee80211w=2" ;;
            wpa2-pmf-required)
                echo "        key_mgmt=WPA-PSK-SHA256"; echo "        psk=\"$PSK\""
                echo "        ieee80211w=2" ;;
        esac
        echo "}"
    } > "$_wpas"

    wpa_supplicant -B -i "$STA" -c "$_wpas" -P "/tmp/wifi/wpas-$_mode.pid" \
        > "/tmp/wifi/wpas-$_mode.log" 2>&1
    if _wifi_wait "assoc $_mode" 150 \
            sh -c "wpa_cli -i $STA status 2>/dev/null | grep -q wpa_state=COMPLETED"; then
        echo "-- station view (wpa_cli status: AKM + ciphers) --"
        runs "wpa_cli -i $STA status | grep -E \
'key_mgmt|pairwise_cipher|group_cipher|mgmt_group_cipher|pmf|wpa_state'"
        echo "-- station view (iw dev $STA link) --"
        runs "iw dev $STA link | grep -iE 'SSID|freq|RX|TX' | head -4"
        echo "-- AP view (hostapd_cli get_config: negotiated suite) --"
        runs "hostapd_cli -i $AP get_config | grep -E \
'key_mgmt|_pairwise|group_cipher|group_mgmt|_cipher'"
        echo "-- AP view: the associated station's negotiated suite --"
        runs "hostapd_cli -i $AP all_sta | grep -iE \
'^[0-9a-f]{2}:|AKMSuiteSelector|dot11RSNA|wpa_akm|cipher|flags' | head -8"
    else
        echo "[station failed to associate; see log]"
        tail -8 "/tmp/wifi/wpas-$_mode.log"
    fi

    # --- tear down before the next mode --------------------------------------
    wpa_cli -i "$STA" terminate >/dev/null 2>&1
    pkill -x hostapd 2>/dev/null
    _wifi_wait "AP down" 30 sh -c "! pgrep -x hostapd >/dev/null" || true
}

echo "## radios: PHYS=$PHYS IFACES=$IFACES"
echo "## NOTE: labpass123 is a lab-only passphrase; no real key is shown."

demo_mode wpa2-ccmp         lab-wpa2
demo_mode wpa3-sae-h2e      lab-wpa3
demo_mode owe               lab-owe
demo_mode wpa2-pmf-required lab-pmf

wifi_stop
