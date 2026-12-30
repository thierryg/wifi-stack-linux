#!/bin/sh
# run.sh - run the pipeline of this folder, before and after the fix.
# SPDX-License-Identifier: BSD-3-Clause
: "${LAB:?set by labs/common/lab-run.sh}"
exec sh "$LAB/bench.sh" "$LAB/solution"
