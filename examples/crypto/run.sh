#!/bin/sh
# run.sh - entry point for lab/run-all.sh (and for a direct lab/vm.sh boot).
# Runs the three crypto probes plus the KDF illustration in one VM boot, writing
# one results/crypto-<name>.txt per probe and echoing a combined log to stdout
# (which run-all.sh captures as results/crypto.txt). Each probe is independent
# and also runnable on its own, e.g.:
#   lab/vm.sh "sh examples/crypto/crypto-negotiated.sh" > results/crypto-negotiated.txt
# SPDX-License-Identifier: BSD-3-Clause
set -u
mkdir -p results

run_one() {
    _name=$1; shift
    printf '\n########## crypto-%s ##########\n' "$_name"
    if "$@" > "results/crypto-$_name.txt" 2>&1; then
        echo "[crypto-$_name: ok -> results/crypto-$_name.txt]"
    else
        echo "[crypto-$_name: exited $? -> results/crypto-$_name.txt]"
    fi
    sed -n '1,400p' "results/crypto-$_name.txt"
}

run_one negotiated sh examples/crypto/crypto-negotiated.sh
run_one handshake  sh examples/crypto/crypto-handshake.sh
run_one modules    sh examples/crypto/crypto-modules.sh
run_one kdf        python3 examples/crypto/kdf-demo.py
