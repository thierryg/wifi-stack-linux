#!/bin/sh
# diagnose.sh EVIDENCE-FILE - walk the layers from the bottom up; the first
# probe that finds a fault names the root cause, because everything above it is
# a consequence. Each probe-N-CAUSE.sh prints its evidence, ends with one summary
# line, and exits 0 only when its layer is at fault.
# SPDX-License-Identifier: BSD-3-Clause
evidence=${1:?usage: diagnose.sh EVIDENCE-FILE}
export IF=wlan0 GW=10.42.0.1 STALOG=/tmp/wifi/l20/sta.log APLOG=/tmp/wifi/l20/ap.log
for probe in "${0%/*}"/probe-*.sh; do
    if sh "$probe" > "$evidence" 2>&1; then
        cause=${probe##*-}
        printf '%s\t%s\n' "${cause%.sh}" "$(tail -1 "$evidence")"
        exit 0
    fi
done
printf 'unknown\tevery probe passed\n'
