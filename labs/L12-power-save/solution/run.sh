#!/bin/sh
# L12 solution, simulated fallback: delay added by power save, and wake-up
# reasons from the synthetic event log.
# SPDX-License-Identifier: BSD-3-Clause
set -eu
HWSIM_ARGS="radios=2"
. labs/common/env.sh
# shellcheck source=labs/L12-power-save/testbed.sh
. "$LAB/testbed.sh"

echo "## 1. Delay from AP to station (SIMULATED radio)"
l12_ap 1
iw dev wlan1 set power_save off
run iw dev wlan1 get power_save
l12_delay simulated unicast off 1
l12_delay simulated broadcast off 1
for dtim in 1 3 10; do
    [ "$dtim" = 1 ] || l12_ap "$dtim"
    iw dev wlan1 set power_save on
    run iw dev wlan1 get power_save
    [ "$dtim" != 1 ] || l12_delay simulated unicast on 1
    l12_delay simulated broadcast on "$dtim"
done
runs "ip netns exec ap iw dev wlan0 station dump | grep -E 'Station|DTIM|beacon int'"
run cat "$OUT/dtim.tsv"

echo "## 2. Wake-on-WLAN: hwsim has none"
iw phy phy1 wowlan show > "$OUT/wowlan-hwsim.txt" 2>&1 || true
runs "iw phy phy1 info | grep -ci wowlan"
run cat "$OUT/wowlan-hwsim.txt"

echo "## 3. Wake-up reasons (SYNTHETIC log)"
sh "$LAB/solution/wakeup-report.sh" "$LAB/data/wakeup-SYNTHETIC.log" > "$OUT/wakeup.tsv"
run cat "$OUT/wakeup.tsv"
