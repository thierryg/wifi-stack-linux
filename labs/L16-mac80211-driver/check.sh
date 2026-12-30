#!/bin/sh
# check.sh - L16: do two toy radios associate, ping, and unload cleanly?
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/check-lib.sh
cd "$OUT" || exit 1

# Beacons are the frames with fc=0x0080 sent by radio 0. Their period must be
# 100 TU, or 102.4 ms, within 2 ms on average.
beacon_period() {
    awk '/radio=0 fc=0x0080/ {
             for (i = 1; i <= NF; i++) if ($i ~ /^[0-9]+\.[0-9]+:$/) t = $i + 0
             if (!n++) first = t
             last = t
         }
         END { if (n < 10) exit 1
               ms = (last - first) * 1000 / (n - 1); print n, ms
               exit !(ms > 100.4 && ms < 104.4) }' air.txt
}
# Data frames (type 2) with a payload, after the 4-way handshake: Protected bit
encrypted_data() { grep -Eq 'radio=0 fc=0x42[08]8 .* acked=1' air.txt &&
                   grep -Eq 'radio=1 fc=0x41[08]8 .* acked=1' air.txt; }
completed() { grep -q '^wpa_state=COMPLETED' status.txt && grep -q '^pairwise_cipher=CCMP' status.txt; }
# Not "pmf=" of wpa_cli: that shows what the access point advertises in its RSNE
mfp_active() { grep -Eq 'MFP:[[:space:]]+yes' station.txt; }
ping_ok() { grep -Eq '10 packets transmitted, 10 received' ping.txt; }
tx_status() { [ "$(awk '/tx packets:/ { print $3 }' station.txt)" -ge 10 ] &&
              [ "$(awk '/tx failed:/ { print $3 }' station.txt)" = 0 ]; }
no_alert() { [ -s finished.txt ] && [ ! -s alerts.txt ] && [ ! -s dmesg-alerts.txt ]; }
clean_exit() { [ "$(cat reload-rounds.txt)" = 3 ] && [ ! -s leftovers.txt ]; }

criterion "the module builds without warnings (W=1)" grep -q 'BUILD OK' build.txt
criterion "the access point beacons every 102.4 ms" beacon_period
criterion "the station completes a WPA2 handshake with CCMP" completed
criterion "management frame protection is negotiated" mfp_active
criterion "10 pings out of 10 cross the air" ping_ok
criterion "data frames are encrypted and acknowledged both ways" encrypted_data
criterion "TX status reaches the station statistics" tx_status
criterion "the module unloads after a clean shutdown" grep -q clean unload.txt
criterion "3 unloads under traffic leave nothing behind" clean_exit
criterion "no KASAN, lockdep, or WARNING report in dmesg" no_alert
verdict
