#!/bin/sh
# run.sh - run the diagnose.sh of this folder on six blind cases.
# SPDX-License-Identifier: BSD-3-Clause
: "${LAB:?set by labs/common/lab-run.sh}"
exec sh "$LAB/bench.sh" "$LAB/solution"
