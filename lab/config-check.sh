#!/bin/sh
# config-check.sh FRAGMENT CONFIG - list the fragment options that CONFIG does
# not have, and fail if there is any (a dropped option means a missing
# dependency in the fragment, not something to ignore).
# SPDX-License-Identifier: BSD-3-Clause
set -eu
bad=$(grep -E '^CONFIG_' "$1" | while IFS= read -r line; do
    opt=${line%%=*}
    want=${line#*=}
    got=$(grep -E "^$opt=" "$2" | cut -d= -f2- || true)
    [ "$want" = n ] && [ -z "$got" ] && continue
    [ "$got" = "$want" ] || echo "config-check: $opt wanted $want, got ${got:-unset}"
done)
[ -z "$bad" ] && { echo "config-check: all $(grep -c '^CONFIG_' "$1") options present"; exit 0; }
echo "$bad" >&2
exit 1
