#!/usr/bin/env python3
"""conclude.py RESULTS.csv - name the layer that limits each scenario.

RESULTS.csv has the columns scenario, knob, round, mbps. Print one line per
scenario:  scenario<TAB>layer<TAB>evidence  with layer = cpu, air, bus, window,
or inconclusive.
SPDX-License-Identifier: BSD-3-Clause
"""
import csv
import sys

with open(sys.argv[1], encoding="utf-8") as f:
    rows = list(csv.DictReader(f))
# TODO: compare each knob with the baseline
for scenario in sorted({row["scenario"] for row in rows}):
    print(f"{scenario}\tinconclusive\tno experiment")
