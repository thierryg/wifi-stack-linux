#!/bin/sh
# run.sh - run the experiment plan of this folder.
# SPDX-License-Identifier: BSD-3-Clause
: "${LAB:?set by labs/common/lab-run.sh}"
exec sh "$LAB/bench.sh" "$LAB/solution"
