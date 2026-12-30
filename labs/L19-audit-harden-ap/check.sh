#!/bin/sh
# check.sh - L19: reads the scans and the process state, not only the report.
# SPDX-License-Identifier: BSD-3-Clause
# shellcheck source=labs/common/check-lib.sh
. labs/common/check-lib.sh
b=$OUT/before a=$OUT/after
weak() { awk -F '\t' '$2 == "WEAK" { n++ } END { print n + 0 }' "$1"; }
clean() { [ "$(grep -c . "$1")" -ge 14 ] && [ "$(weak "$1")" -eq 0 ]; }
result() { awk -F '\t' -v k="$2" 'index($1, k) == 1 { print $2 }' "$1/behavior.tsv"; }
air() { # what the hardened beacon announces
    grep -q 'Authentication suites: SAE$' "$a/scan.txt" && grep -q MFP-required "$a/scan.txt" &&
        ! grep -qE 'TKIP|WPA:|WPS:' "$a/scan.txt"
}
unprivileged() {
    [ "$(awk '/^Uid:/ { print $3 }' "$a/status.txt")" -gt 0 ] &&
        [ "$(awk '/^CapBnd:/ { print $2 }' "$a/status.txt")" = 0000000000003000 ] &&
        [ "$(awk '/^Seccomp:/ { print $2 }' "$a/status.txt")" = 2 ]
}
criterion "the audit finds at least 8 weak controls on the vendor AP" [ "$(weak "$b/audit.tsv")" -ge 8 ]
criterion "no weak control is left after hardening" clean "$a/audit.tsv"
criterion "the beacon announces SAE only, PMF required, no WPA, TKIP, or WPS" air
criterion "the running daemon is unprivileged: not root, two capabilities, seccomp" unprivileged
criterion "a modern station connects before and after" \
    [ "$(result "$b" modern)$(result "$a" modern)" = COMPLETEDCOMPLETED ]
criterion "an unprotected deauthentication works before and fails after" \
    [ "$(result "$b" unprotected) $(result "$a" unprotected)" = "disconnected COMPLETED" ]
criterion "the hardened station did receive that frame, and reported it as unprotected" \
    grep -qi unprotected "$a/events.txt"
criterion "a WPA/TKIP station connects before" \
    [ "$(result "$b" WPA/TKIP)" = COMPLETED ]
criterion "the WPA/TKIP station is refused after" \
    sh -c "[ -n '$(result "$a" WPA/TKIP)' ] && [ '$(result "$a" WPA/TKIP)' != COMPLETED ]"
verdict
