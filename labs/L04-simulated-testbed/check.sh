#!/bin/sh
# SPDX-License-Identifier: BSD-3-Clause
PATH=/opt/venv/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin
. labs/common/check-lib.sh
cap=$OUT/testbed.pcap
count() { tshark -r "$cap" -Y "$1" 2>/dev/null | wc -l; }
at_least() { [ -s "$cap" ] && [ "$(count "$2")" -ge "$1" ]; }
none() { [ -s "$cap" ] && [ "$(count "$1")" -eq 0 ]; }
separate() {
    ip netns exec ap ip link show wlan0 && ip netns exec sta ip link show wlan1 &&
        ! ip netns exec ap ip link show wlan1
}
criterion "wlan0 and wlan1 live in separate namespaces" separate
criterion "the station completed WPA2-PSK" \
    sh -c 'grep -q "wpa_state=COMPLETED" "$0" && grep -q "key_mgmt=WPA2-PSK" "$0"' "$OUT/sta-status.txt"
criterion "the ping has no loss" grep -q ' 0% packet loss' "$OUT/ping.txt"
criterion "the capture holds the 4-way handshake" at_least 4 eapol
criterion "data frames are protected on the air" at_least 10 'wlan.fc.type == 2 && wlan.fc.protected == 1'
criterion "no ICMP is readable without the key" none icmp
criterion "ICMP is readable with the key" grep -q 'Echo (ping) reply' "$OUT/decrypted.txt"
verdict
