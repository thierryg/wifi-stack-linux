#!/bin/sh
# diagnose.sh EVIDENCE-FILE - find the root cause of the current case.
#
# Print one line, CAUSE<TAB>evidence, with CAUSE one of:
#   rfkill regulatory pmf psk address medium
# and write the output that proves it to EVIDENCE-FILE.
# You are on the station (wlan0). `ip netns exec apns ...` is the access point.
# Logs: /tmp/wifi/l20/sta.log and /tmp/wifi/l20/ap.log.
# SPDX-License-Identifier: BSD-3-Clause
evidence=${1:?usage: diagnose.sh EVIDENCE-FILE}

# TODO: one probe per layer, from the bottom up. This one is only an example.
wpa_cli -i wlan0 status > "$evidence" 2>&1
printf 'unknown\t%s\n' "$(grep wpa_state= "$evidence")"
