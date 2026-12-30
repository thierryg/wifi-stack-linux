#!/bin/sh
# ap-audit.sh - audit one access point from three sides.
#
#   ap-audit.sh CONF SCAN UNIT PROC
#
#   CONF  hostapd.conf, as installed (its mode matters)
#   SCAN  output of `iw dev IFACE scan` for this AP: what the air really shows
#   UNIT  systemd unit of the daemon
#   PROC  copy of /proc/PID/status of the running daemon
#
# Prints one line per control: ID<TAB>PASS|WEAK<TAB>control<TAB>evidence.
# Read-only. The radio controls (R) read the scan, not the configuration: a
# setting that never reached the beacon does not count.
# SPDX-License-Identifier: BSD-3-Clause
# shellcheck disable=SC2016  # the sh -c snippets expand their own arguments
set -u
conf=${1:?CONF} scan=${2:?SCAN} unit=${3:?UNIT} proc=${4:?PROC}

# report ID "control" "evidence" COMMAND...: PASS when COMMAND succeeds
report() {
    _id=$1 _what=$2 _proof=$3; shift 3
    if "$@" >/dev/null 2>&1; then _s=PASS; else _s=WEAK; fi
    printf '%s\t%s\t%s\t%s\n' "$_id" "$_s" "$_what" "$_proof"
}
no() { ! "$@"; }
val() { sed -n "s/^$1=//p" "$conf" | tail -1; }            # last one wins
seen() { sed -n "s/^[[:space:]*]*$1: *//p" "$scan" | sort -u | paste -sd, -; }

ciphers="group $(seen 'Group cipher'); pairwise $(seen 'Pairwise ciphers')"
akms=$(seen 'Authentication suites')
rsncap=$(grep -m1 'MFP-' "$scan" | sed 's/^[[:space:]*]*//')
secret=$(val sae_password); [ -n "$secret" ] || secret=$(val wpa_passphrase)
secret=${secret%%|*}
mode=$(stat -c %a "$conf")
score=$(systemd-analyze security --offline=true --no-pager "$unit" 2>/dev/null |
    sed -n 's/.*exposure level for [^:]*: \([0-9.]*\).*/\1/p')
uid=$(awk '/^Uid:/ { print $3 }' "$proc")
cap=$(awk '/^CapEff:/ { print $2 }' "$proc")
bnd=$(awk '/^CapBnd:/ { print $2 }' "$proc")
seccomp=$(awk '/^Seccomp:/ { print $2 }' "$proc")

report R1 "WPA version 1 is off" "$(grep -c '^[[:space:]]*WPA:' "$scan") WPA element in the beacon" \
    no grep -q '^[[:space:]]*WPA:' "$scan"
report R2 "no TKIP" "$ciphers" no grep -q TKIP "$scan"
report R3 "no PSK: SAE, OWE, or 802.1X" "AKM ${akms:-none}" \
    sh -c '[ -n "$1" ] && ! echo "$1" | grep -q PSK' sh "$akms"
report R4 "management frame protection required" "${rsncap:-no MFP bit in the RSNE}" \
    grep -q 'MFP-required' "$scan"
report R5 "WPS is off" "beacon: $(grep -c '^[[:space:]]*WPS:' "$scan"), wps_state=$(val wps_state)" \
    sh -c '! grep -q "^[[:space:]]*WPS:" "$1" && [ "${2:-0}" = 0 ]' sh "$scan" "$(val wps_state)"
report C1 "SAE uses hash-to-element only" "sae_pwe=$(val sae_pwe)" [ "$(val sae_pwe)" = 1 ]
report C2 "beacon protection" "beacon_prot=$(val beacon_prot)" [ "$(val beacon_prot)" = 1 ]
report C3 "station isolation" "ap_isolate=$(val ap_isolate)" [ "$(val ap_isolate)" = 1 ]
report C4 "secret of at least 16 characters" "${#secret} characters" [ "${#secret}" -ge 16 ]
report C5 "the file that holds the secret is private" "mode $mode" \
    sh -c 'case $1 in *00) ;; *) exit 1 ;; esac' sh "$mode"
report D1 "systemd exposure at most 2.5" "exposure ${score:-unknown}" \
    awk -v s="${score:-10}" 'BEGIN { exit !(s <= 2.5) }'
report D2 "the daemon does not run as root" "uid $uid" [ "$uid" != 0 ]
# 0x3000 = CAP_NET_ADMIN (bit 12) | CAP_NET_RAW (bit 13)
report D3 "only CAP_NET_ADMIN and CAP_NET_RAW" "CapEff $cap, CapBnd $bnd" \
    sh -c '[ $((0x$1 & ~0x3000)) -eq 0 ] && [ $((0x$2 & ~0x3000)) -eq 0 ]' sh "$cap" "$bnd"
report D4 "system calls are filtered" "Seccomp $seccomp (2 = filter)" [ "$seccomp" = 2 ]
