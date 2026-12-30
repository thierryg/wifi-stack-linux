#!/bin/sh
# L12 start: one measurement without power save. Complete the TODO items.
# SPDX-License-Identifier: BSD-3-Clause
set -eu
HWSIM_ARGS="radios=2"
. labs/common/env.sh
# shellcheck source=labs/L12-power-save/testbed.sh
. "$LAB/testbed.sh"

l12_ap 1
iw dev wlan1 set power_save off
l12_delay simulated broadcast off 1
# TODO 1: enable power save, then measure broadcast delay for DTIM 1, 3 and 10
# TODO 2: measure unicast delay with power save off and on
# TODO 3: write a script that reads data/wakeup-SYNTHETIC.log, or your own
#         `iw event -t` log, and writes $OUT/wakeup.tsv:
#         source<TAB>time<TAB>reason, one line per wake-up
run cat "$OUT/dtim.tsv"
