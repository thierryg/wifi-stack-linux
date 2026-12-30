#!/bin/sh
# run.sh - compare the vendor access point with the one of this folder.
# SPDX-License-Identifier: BSD-3-Clause
: "${LAB:?set by labs/common/lab-run.sh}"
exec sh "$LAB/bench.sh" "$LAB/solution"
