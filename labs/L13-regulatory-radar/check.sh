#!/bin/sh
# Check the results of L13. Reads only what the learner's run wrote to $OUT.
# shellcheck disable=SC2016
. labs/common/check-lib.sh
criterion "driver hints for two countries end in an intersection (98)" \
    grep -q "^country 98" "$OUT/reg-driver-hints.txt"
criterion "the channel table differs between countries" sh -c '
    [ "$(awk -F "\t" "\$1 ~ /^[A-Z][A-Z]\$/ { t[\$1] = t[\$1] \$2 \$3 } END { for (c in t) print t[c] }" \
        "$OUT/channels.tsv" | sort -u | wc -l)" -ge 2 ]'
criterion "the AP started on a radar channel, after the availability check" sh -c '
    grep -q "channel 52 (5260 MHz)" "$OUT/ap-before.txt" &&
    grep -q "DFS-CAC-COMPLETED success=1 freq=5260" "$OUT/hostapd.log"'
criterion "hostapd received the radar event" grep -q "DFS-RADAR-DETECTED freq=5260" "$OUT/hostapd.log"
criterion "the AP left the channel" sh -c '
    grep -q "channel [0-9]" "$OUT/ap-after.txt" && ! grep -q "channel 52 " "$OUT/ap-after.txt"'
criterion "the station followed without a new association" sh -c '
    ap=$(sed -n "s/.*channel [0-9]* (\([0-9]*\) MHz).*/\1/p" "$OUT/ap-after.txt")
    [ -n "$ap" ] && grep -q "freq: $ap" "$OUT/sta-after.txt" &&
    [ "$(grep -c CTRL-EVENT-CONNECTED "$OUT/wpas.log")" -eq 1 ]'
criterion "channel 52 is unavailable (non-occupancy period)" \
    grep -q "DFS state: unavailable" "$OUT/channel52-after.txt"
verdict
