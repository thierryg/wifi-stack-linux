#!/bin/sh
# crypto-modules.sh - show the kernel crypto that mac80211 uses for Wi-Fi data
# and management-frame protection: the /proc/crypto entries for ccm/gcm/cmac/aes
# that back CCMP/GCMP/BIP software crypto, and the key state mac80211 exposes in
# debugfs (cipher name and key index only -- NEVER key bytes). On hwsim there is
# no crypto offload, so every cipher runs in software through the kernel crypto
# API, which is exactly what we want to see. Runs inside the lab VM.
#   lab/vm.sh "sh examples/crypto/crypto-modules.sh" > results/crypto-modules.txt
# SPDX-License-Identifier: BSD-3-Clause
set -u
# shellcheck source=/dev/null
. lab/wifi-env.sh

echo "## kernel crypto API: AEAD/MAC transforms behind CCMP, GCMP and BIP"
runs "grep -E 'name|driver|type' /proc/crypto | grep -iE \
'ccm|gcm|cmac|gmac|aes|michael' | sort -u | head -40"

echo; echo "## the named transforms mac80211 requests (crypto_alloc_* targets)"
for alg in "ccm(aes)" "gcm(aes)" "cmac(aes)" "aes"; do
    runs "grep -A2 \"driver *: .*$alg\" /proc/crypto 2>/dev/null | head -6 || true"
done
runs "awk '/^name/{n=\$3} /^driver/{d=\$3} /^$/{if(n)print n\" -> \"d; n=d=\"\"}' \
/proc/crypto | grep -iE 'ccm|gcm|cmac|aes' | sort -u"

echo; echo "## bring up a CCMP link so a key is actually installed"
wifi_ap wpa2 wlan0 lab-ccmp 6
wifi_sta wpa2 wlan1 lab-ccmp

echo; echo "## mac80211 key state in debugfs (cipher + key index, NOT the bytes)"
runs "find /sys/kernel/debug/ieee80211 -name keys -type d"
runs "find /sys/kernel/debug/ieee80211 -name algorithm 2>/dev/null | \
while read -r a; do d=\$(dirname \"\$a\"); \
printf '%s  algorithm=%s keyidx=%s\n' \"\$d\" \
\"\$(cat \"\$a\" 2>/dev/null)\" \"\$(cat \"\$d/keyidx\" 2>/dev/null)\"; done"

echo; echo "## iw can show the installed cipher suites without any key bytes"
runs "iw dev wlan1 link | grep -iE 'ssid|connected' "
runs "lsmod | awk 'NR==1 || /mac80211|cfg80211|hwsim|ccm|gcm|aes/'"

wifi_stop
