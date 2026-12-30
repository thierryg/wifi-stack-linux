#!/bin/sh
# Inject each fault, and name the reason the kernel gives for dropping it.
# SPDX-License-Identifier: BSD-3-Clause
. "$LAB/setup.sh"
drgn --no-default-symbols --extra-symbols "/usr/lib/modules/$(uname -r)/kernel/net/mac80211/mac80211.ko" \
    "$LAB/drop-reasons.py" > "$OUT/reasons.txt"
run sed -n '1,8p' "$OUT/reasons.txt"

# Reasons above 0xffff belong to a subsystem: number = subsystem << 16 | reason.
# mac80211 is subsystem 1, and the tracepoint prints only the core reasons by
# name. The filter leaves out the core reasons: frees in the IP stack, sockets.
record() {      # record NAME COMMAND...: trace the drops while COMMAND runs
    _name=$1; shift
    trace-cmd reset >/dev/null 2>&1
    trace-cmd start -e skb:kfree_skb -f 'reason >= 65536' >/dev/null 2>&1
    "$@"
    sleep 0.3
    trace-cmd stop
    trace-cmd show | grep -v '^#' > "$OUT/$_name.trace"
}
# summary NAME: "count reason" for each reason in the trace, most frequent first
summary() {
    sed -n 's/.*reason: *\(0x[0-9a-f]*\).*/\1/p' "$OUT/$1.trace" | sort | uniq -c | sort -rn
}

# What is dropped when nothing is wrong? That is noise for the next step.
record baseline sleep 3
echo "baseline:"; summary baseline
summary baseline | awk '{ print $2 }' > "$OUT/noise.txt"

printf 'fault\tcount\treason\n' > "$OUT/drops.tsv"
for fault in A B C D E F; do
    record "fault-$fault" python3 "$LAB/inject.py" "$fault"
    summary "fault-$fault" | grep -vwFf "$OUT/noise.txt" | head -1 | while read -r n number; do
        name=$(awk -v n="$((number))" '$1 == n { print $2 }' "$OUT/reasons.txt")
        printf '%s\t%s\t%s\n' "$fault" "$n" "${name:-$number}"
    done >> "$OUT/drops.tsv"
done
trace-cmd reset >/dev/null 2>&1
run cat "$OUT/drops.tsv"
runs "grep -vwFf $OUT/noise.txt $OUT/fault-C.trace | head -2"
runs "sort -n $OUT/reasons.txt | grep -E 'UNHANDLED_MGMT$'"
# The connection survived all of it
wpa_cli -i wlan1 status | grep wpa_state | tee "$OUT/after.txt"
runs "iw dev wlan0 station dump | grep -E 'Station|drop|duplicate'"
runs 'ls /sys/kernel/debug/ieee80211/phy0/statistics'
