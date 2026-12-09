#!/bin/sh
# stack-dbus.sh - how the user-space managers expose the stack on D-Bus:
# iwd (net.connman.iwd), NetworkManager (org.freedesktop.NetworkManager) and
# wpa_supplicant (fi.w1.wpa_supplicant1). Runs inside the lab VM.
#   lab/vm.sh "sh examples/stack/stack-dbus.sh" > results/stack-dbus.txt
# SPDX-License-Identifier: BSD-3-Clause
set -u
# shellcheck source=/dev/null
. lab/wifi-env.sh

echo "## iwd - service net.connman.iwd (ELL-based, kernel-offload supplicant)"
wifi_sta_iwd
# The well-known bus name iwd owns/activates is the stable fact; the object
# tree needs iwd fully up (which in turn needs the kernel crypto AF_ALG algos).
runs "busctl --system list | grep -i iwd || echo '(net.connman.iwd not on bus)'"
runs "busctl --system tree net.connman.iwd 2>&1 | head -40"

echo; echo "## wpa_supplicant - service fi.w1.wpa_supplicant1 (-u D-Bus mode)"
runs "busctl --system introspect fi.w1.wpa_supplicant1 /fi/w1/wpa_supplicant1 \
| grep -E 'interface -|CreateInterface|Get|Scan|property' | head -25"

echo; echo "## NetworkManager - org.freedesktop.NetworkManager (wifi device)"
wifi_nm
runs "busctl --system tree org.freedesktop.NetworkManager | head -40"
run nmcli -t -f RUNNING,STATE,WIFI general status
run nmcli device status

wifi_stop
