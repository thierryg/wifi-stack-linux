#!/bin/sh
# check.sh - L15: does the cfg80211 driver scan, connect, and unload cleanly?
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/check-lib.sh
cd "$OUT" || exit 1

only_expected_bss() {
    grep -q '^BSS 02:00:00:15:00:01' scan.txt && grep -Eq 'freq: 2437' scan.txt &&
        grep -q 'signal: -42.00 dBm' scan.txt && grep -q 'SSID: toy-ap' scan.txt
}
quiet_channel() { [ -s scan-ch1.txt ] && ! grep -Eq '^BSS|failed' scan-ch1.txt; }
refused() { grep -Eq 'timed out|failed to connect' connect-bad.txt; }
sent_packets() { [ "$(awk '/tx packets:/ { print $3 }' station.txt)" -ge 3 ]; }
no_alert() { [ -s finished.txt ] && [ ! -s alerts.txt ] && [ ! -s dmesg-alerts.txt ]; }
clean_exit() { [ "$(cat reload-rounds.txt)" = 5 ] && [ ! -s leftovers.txt ]; }

criterion "the module builds without warnings (W=1)" grep -q 'BUILD OK' build.txt
criterion "a scan reports toy-ap, on 2437 MHz, at -42 dBm" only_expected_bss
criterion "a scan limited to channel 1 reports nothing" quiet_channel
criterion "an unknown SSID ends in a connection failure" refused
criterion "the interface connects to toy-ap" grep -q '^Connected to 02:00:00:15:00:01' link.txt
criterion "the station entry counts at least 3 sent packets" sent_packets
criterion "disconnect is reported to user space" grep -q 'disconnected' events.txt
criterion "the link is down after disconnect" grep -q 'Not connected' link-after.txt
criterion "5 unloads during a scan leave nothing behind" clean_exit
criterion "no KASAN, lockdep, or WARNING report in dmesg" no_alert
verdict
