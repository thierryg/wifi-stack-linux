#!/bin/sh
# Compute the cases of cases.tsv, then the airtime figures.
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
python3 "$LAB/solution/phyrate.py" rates "$LAB/cases.tsv" > "$OUT/rates.tsv"
python3 "$LAB/solution/phyrate.py" airtime > "$OUT/airtime.tsv"
cat "$OUT/rates.tsv" "$OUT/airtime.tsv"
