#!/bin/sh
# env.sh - sourced by every lab script, inside the lab VM only.
#
#   [HWSIM_ARGS="radios=4 mlo=1"] . labs/common/env.sh
#
# Loads mac80211_hwsim with HWSIM_ARGS, then lab/wifi-env.sh, whose helpers
# (run, runs, wifi_ap, wifi_sta, wifi_scan, wifi_monitor, wifi_stop) are
# available. LAB is the lab's folder, OUT the writable result directory.
# Adds: lab_ns NAME PHY..., lab_wait SECONDS COMMAND..., pass, fail, verdict.
# SPDX-License-Identifier: BSD-3-Clause
: "${LAB:?set by labs/common/lab-run.sh}" "${OUT:?set by labs/common/lab-run.sh}"
# virtme-ng starts the guest shell with a default PATH
export PATH=/opt/venv/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
mkdir -p "$OUT"
if [ -n "${HWSIM_ARGS:-}" ]; then
    # shellcheck disable=SC2086
    modprobe mac80211_hwsim $HWSIM_ARGS
fi
. lab/wifi-env.sh

# lab_ns NAME PHY...: create a network namespace and move whole radios into it
lab_ns() {
    _ns=$1; shift
    ip netns add "$_ns" && ip netns exec "$_ns" ip link set lo up
    for _p in "$@"; do iw phy "$_p" set netns name "$_ns" || return 1; done
}

# lab_wait SECONDS COMMAND...: poll until COMMAND succeeds
lab_wait() {
    _n=$(($1 * 5)); shift
    while ! "$@" >/dev/null 2>&1; do
        _n=$((_n - 1)); [ "$_n" -gt 0 ] || { echo "timeout: $*" >&2; return 1; }
        sleep 0.2
    done
}
