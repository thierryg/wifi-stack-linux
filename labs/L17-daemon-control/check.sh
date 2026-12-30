#!/bin/sh
# Check the results of L17. Reads only what the learner's run wrote to $OUT.
# shellcheck disable=SC2016
. labs/common/check-lib.sh
ev=$OUT/events.jsonl
ap0=$(sed -n 's/^ap0=//p' "$OUT/bssids.txt") ap1=$(sed -n 's/^ap1=//p' "$OUT/bssids.txt")
export ev ap0 ap1
# has FILTER: true if a recorded event matches the jq filter
has() { jq -se --arg a "$ap0" --arg b "$ap1" "map(select($1)) | length > 0" "$ev"; }
criterion "the log is one JSON object per line" sh -c 'jq -es "length > 1" "$ev"'
criterion "roam detected, with the old and the new BSSID" \
    has '.event == "roam" and .old == $a and .bssid == $b'
criterion "gateway checked after the roam" has '.event == "roam" and .gateway == true'
criterion "disconnection detected, with a reason code" \
    has '.event == "disconnect" and .bssid == $b and (.reason | type) == "number"'
criterion "scan of the known frequencies accepted by the daemon" \
    has '.event == "disconnect" and (.action | startswith("SCAN freq=")) and .reply == "OK"'
criterion "reconnection to the other AP, with the outage and a gateway check" \
    has '.event == "connected" and .bssid == $a and .outage > 0 and .gateway == true'
verdict
