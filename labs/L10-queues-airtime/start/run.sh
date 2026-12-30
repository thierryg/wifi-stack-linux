#!/bin/sh
# L10 start: the test bed works, the comparison is missing.
# SPDX-License-Identifier: BSD-3-Clause
set -eu
HWSIM_ARGS="radios=3"
. labs/common/env.sh
# shellcheck source=labs/L10-queues-airtime/sim/testbed.sh
. "$LAB/sim/testbed.sh"

measure idle -
# TODO 1: measure under load with AQL disabled, then enabled (measure.sh)
# TODO 2: write to $OUT/conclusion.txt, in one sentence, the source of the data
#         (measured or simulated), both 95th percentiles, and where the backlog is
run cat "$OUT/latency.tsv"
