#!/bin/sh
# Inject each fault, and name the reason the kernel gives for dropping it.
# SPDX-License-Identifier: BSD-3-Clause
. "$LAB/setup.sh"
# TODO 0: what does the kernel drop when nothing is wrong? Record a baseline.
printf 'fault\tcount\treason\n' > "$OUT/drops.tsv"
for fault in A B C D E F; do
    # TODO 1: start tracing skb:kfree_skb. Which reasons belong to mac80211?
    python3 "$LAB/inject.py" "$fault"
    # TODO 2: stop, and save the trace to $OUT/fault-$fault.trace
    # TODO 3: turn the reason number into a name. drop-reasons.py prints the
    #         table, and so does net/mac80211/drop.h once you count.
    printf '%s\t%s\t%s\n' "$fault" 0 unknown >> "$OUT/drops.tsv"
done
cat "$OUT/drops.tsv"
