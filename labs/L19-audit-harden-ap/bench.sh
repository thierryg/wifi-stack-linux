#!/bin/sh
# bench.sh DIR - audit the vendor's access point, then the one in DIR.
#
# Each side installs its hostapd.conf and hostapd.service, runs the unit in a
# real systemd (systemd-box.sh), then collects in $OUT/before and $OUT/after:
#   scan.txt     what a station sees on the air
#   status.txt   /proc/PID/status of the daemon
#   audit.tsv    result of ap-audit.sh
#   events.txt   nl80211 events around the deauthentication frame
#   behavior.tsv three experiments: modern station, WPA/TKIP station, and an
#                unprotected deauthentication frame
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
dir=${1:?usage: bench.sh DIR}
box() { sh "$LAB/systemd-box.sh" "$@"; }
state() { wpa_cli -i "$1" status 2>/dev/null | sed -n 's/^wpa_state=//p'; }

# station IFACE "network block lines": connect, print the final state
station() {
    # sae_pwe=2: this station can do hash-to-element, and the older method too
    printf 'ctrl_interface=/run/wpa_supplicant\nsae_pwe=2\nnetwork={\nssid="ACME-GW"\n%s\n}\n' "$2" > "/tmp/wifi/$1.conf"
    wpa_supplicant -B -i "$1" -c "/tmp/wifi/$1.conf" -f "$o/$1.log" -P "/tmp/wifi/$1.pid" >/dev/null 2>&1
    lab_wait 12 sh -c "wpa_cli -i $1 status | grep -q wpa_state=COMPLETED" 2>/dev/null
    state "$1"
}
leave() { wpa_cli -i "$1" terminate >/dev/null 2>&1; lab_wait 5 sh -c "! pgrep -F /tmp/wifi/$1.pid" 2>/dev/null; }

phase() { # phase NAME DIR
    o=$OUT/$1
    mkdir -p "$o" /etc/hostapd
    install -m "$3" "$2/hostapd.conf" /etc/hostapd/hostapd.conf
    install -m 0644 "$2/hostapd.service" "$o/hostapd.service"
    # This hostapd is built without CONFIG_WPS: it refuses the WPS lines, so the
    # running copy leaves them out. The audit still reads the original file.
    cp /etc/hostapd/hostapd.conf "$o/hostapd.conf"
    timeout 2 hostapd /etc/hostapd/hostapd.conf > "$o/wps-refused.txt" 2>&1
    sed -i '/^\(wps_state\|ap_pin\|config_methods\|eap_server\)=/d' /etc/hostapd/hostapd.conf
    box run tee /run/systemd/system/hostapd.service < "$2/hostapd.service" >/dev/null
    box run systemctl daemon-reload
    box run mkdir -p /run/hostapd
    box run systemctl restart hostapd
    lab_wait 15 sh -c 'iw dev wlan0 info | grep -q "type AP"'
    sleep 1
    box run systemctl status hostapd --no-pager > "$o/unit-status.txt" 2>&1
    cat "/proc/$(pgrep -x hostapd | tail -1)/status" > "$o/status.txt"
    lab_wait 15 sh -c "iw dev wlan1 scan flush | tee '$o/scan.txt' | grep -q 'SSID: ACME-GW'"
    (umask 077; cp /etc/hostapd/hostapd.conf "$o/running.conf")
    sh "$LAB/ap-audit.sh" "$o/hostapd.conf" "$o/scan.txt" "$o/hostapd.service" "$o/status.txt" > "$o/audit.tsv"

    secret=$(sed -n 's/^\(sae_password\|wpa_passphrase\)=//p' "$2/hostapd.conf" | tail -1)
    modern=$(station wlan1 "key_mgmt=SAE WPA-PSK WPA-PSK-SHA256
ieee80211w=1
sae_password=\"$secret\"
psk=\"$secret\"")
    # hostapd's own test command (CONFIG_TESTING_OPTIONS) sends the frame in
    # clear. The station cannot tell it from a frame with a forged address.
    iw event -t > "$o/events.txt" &
    listener=$!
    sleep 1
    box run hostapd_cli -i wlan0 raw "DEAUTHENTICATE $(cat /sys/class/net/wlan1/address) reason=7 test=0"
    sleep 2
    kill "$listener"
    if grep -q 'CTRL-EVENT-DISCONNECTED.*reason=7' "$o/wlan1.log"; then kick=disconnected
    else kick=$(state wlan1); fi
    leave wlan1
    legacy=$(station wlan2 "proto=WPA
key_mgmt=WPA-PSK
pairwise=TKIP
group=TKIP
psk=\"$secret\"")
    leave wlan2
    printf 'modern station (SAE or PSK, PMF capable)\t%s\nunprotected deauthentication\t%s\nWPA/TKIP station\t%s\n' \
        "$modern" "$kick" "$legacy" | tee "$o/behavior.tsv"
    box run systemctl stop hostapd
    box run journalctl -u hostapd --no-pager -o cat > "$o/journal.txt" 2>&1
}

iw reg set FR
box start || exit 1
echo "== before: vendor configuration"; phase before "$LAB/vendor" 0644
echo "== after: $dir";                  phase after "$dir" 0600
box stop
sh "$LAB/compare.sh" "$OUT/before/audit.tsv" "$OUT/after/audit.tsv" | tee "$OUT/report.md"
