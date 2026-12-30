# setup.sh - an AP and a station in two namespaces, and one-way UDP traffic.
# Sourced by start/run.sh and solution/run.sh.
#   send NS ADDRESS COUNT    COUNT datagrams of 1000 bytes, sent from NS
# shellcheck shell=sh
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
lab_ns ap phy0
lab_ns sta phy1
# No IPv6 and no ARP later on: background traffic would blur the counts
for ns in ap sta; do ip netns exec "$ns" sysctl -qw net.ipv6.conf.all.disable_ipv6=1; done
_wifi_hostapd_conf /tmp/ap.conf wpa2 lab-tx 6 wlan0
_wifi_wpas_conf /tmp/sta.conf wpa2 lab-tx
ip netns exec ap ip addr add 192.0.2.1/24 dev wlan0
ip netns exec sta ip addr add 192.0.2.2/24 dev wlan1
ip netns exec ap hostapd -B /tmp/ap.conf > /tmp/hostapd.log
ip netns exec sta wpa_supplicant -B -i wlan1 -c /tmp/sta.conf > /tmp/wpas.log
lab_wait 30 sh -c 'wpa_cli -i wlan1 status | grep -q wpa_state=COMPLETED'
# Resolve addresses and let the Block Ack session start before anything is counted
ip netns exec ap ping -q -c 20 -i 0.05 192.0.2.2 | tail -2
ip netns exec ap ip neigh change 192.0.2.2 dev wlan0 nud permanent
ip netns exec sta ip neigh change 192.0.2.1 dev wlan1 nud permanent

# A bound socket on each side keeps the receiver from sending ICMP errors
for ns in ap sta; do
    ip netns exec "$ns" python3 -c '
import socket
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("", 9))
while True:
    s.recv(2048)' &
done
lab_wait 10 sh -c 'for ns in ap sta; do ip netns exec $ns ss -Hlun sport = 9 | grep -q . || exit 1; done'

send() {
    ip netns exec "$1" python3 -c '
import socket, sys, time
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
for i in range(int(sys.argv[2])):
    s.sendto(bytes(1000), (sys.argv[1], 9))
    time.sleep(0.005)' "$2" "$3"
}
