#!/bin/sh
# SPDX-License-Identifier: BSD-3-Clause
. "$LAB/setup.sh"
sh "$LAB/start/map.sh" > "$OUT/map.tsv"
cat "$OUT/map.tsv"
