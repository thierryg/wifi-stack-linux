#!/bin/sh
# check-lib.sh - sourced by every check.sh.
#
#   criterion "text" COMMAND...    PASS if COMMAND succeeds, else FAIL
#   verdict                        last line: exit 0 only if everything passed
# SPDX-License-Identifier: BSD-3-Clause
: "${OUT:?directory that holds the learner results}"
_failed=0 _count=0
criterion() {
    _text=$1; shift; _count=$((_count + 1))
    if "$@" >/dev/null 2>&1; then echo "PASS: $_text"
    else echo "FAIL: $_text"; _failed=$((_failed + 1)); fi
}
verdict() {
    echo "$((_count - _failed))/$_count criteria passed"
    [ "$_count" -gt 0 ] && [ "$_failed" -eq 0 ]
}
