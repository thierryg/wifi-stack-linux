#!/usr/bin/env python3
"""conclude.py RESULTS.csv - name the layer that limits each scenario.

The limiting resource is the one to which throughput is sensitive. For each knob,
effect = median / median(base), or its inverse when that is larger. The largest
effect wins if it exceeds the noise and clearly beats the second one; otherwise
the honest answer is "inconclusive".

Prints scenario<TAB>layer<TAB>evidence.
SPDX-License-Identifier: BSD-3-Clause
"""
import collections
import csv
import statistics
import sys

MIN_EFFECT = 1.4     # a knob that halves or doubles a resource must show this
MIN_LEAD = 1.15      # and lead the runner-up by this factor

runs = collections.defaultdict(lambda: collections.defaultdict(list))
with open(sys.argv[1], encoding="utf-8") as f:
    for row in csv.DictReader(f):
        runs[row["scenario"]][row["knob"]].append(float(row["mbps"] or 0))

for scenario, knobs in runs.items():
    base = statistics.median(knobs.pop("base", [0]))
    if not base or not knobs:
        print(f"{scenario}\tinconclusive\tno baseline or no experiment")
        continue
    spread = {k: (min(v), max(v)) for k, v in knobs.items()}
    median = {k: max(statistics.median(v), 0.01) for k, v in knobs.items()}
    effect = {k: max(m / base, base / m) for k, m in median.items()}
    first, second = (sorted(effect, key=effect.get, reverse=True) + [None])[:2]
    lead = effect[first] / (effect[second] if second else 1)
    layer = first if effect[first] >= MIN_EFFECT and lead >= MIN_LEAD else "inconclusive"
    detail = ", ".join(f"{k} {m / base:.2f}" for k, m in median.items())
    print(f"{scenario}\t{layer}\tbase {base:.1f} Mbit/s; ratio to base: {detail}; "
          f"{first} runs {spread[first][0]:.1f}-{spread[first][1]:.1f}")
