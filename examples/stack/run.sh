#!/bin/sh
# run.sh - entry point for lab/run-all.sh. Runs the four stack probes in one VM
# boot, producing results/stack.txt. Each probe is also runnable on its own to
# produce results/stack-<name>.txt:
#   lab/vm.sh "sh examples/stack/stack-introspect.sh" > results/stack-introspect.txt
# SPDX-License-Identifier: BSD-3-Clause
set -u
for s in introspect nl80211 assoc dbus; do
    printf '\n########## stack-%s ##########\n' "$s"
    sh "examples/stack/stack-$s.sh" || echo "[stack-$s exited $?]"
done
