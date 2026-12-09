#!/bin/sh
# run-all.sh - run the tool scripts of examples/tools/ in the lab VM, writing
# results/tools-<script>.txt (the "$ command" lines and their real output) and
# results/versions.txt. Runs inside the lab container (make lab).
#
#   sh lab/run-all.sh [NAME...]     default: every examples/tools/*.sh, then
#                                   every examples/*/run.sh
# NAME is either a script of examples/tools/ without .sh (10-iw), or a directory
# of examples/ that has a run.sh. A run.sh runs in the VM with /work as current
# directory; its standard output goes to results/<dir>.txt.
# Each script boots its own VM (a fresh kernel and fresh virtual radios), so the
# scripts are independent of each other.
# SPDX-License-Identifier: BSD-3-Clause
set -u
mkdir -p results
{
    echo "lab kernel:   $(cat "${KIMG_DIR:-/opt/kernel}/release")"
    echo "iw:           $(iw --version 2>/dev/null)"
    echo "wpa_supplicant: $(wpa_supplicant -v 2>/dev/null | sed -n 1p)"
    echo "hostapd:      $(hostapd -v 2>&1 | sed -n 1p)"
    echo "iwd:          $(/usr/libexec/iwd --version 2>/dev/null || iwctl --version 2>/dev/null)"
    echo "NetworkManager: $(NetworkManager --version 2>/dev/null)"
    echo "qemu:         $(qemu-system-x86_64 --version | sed -n 1p)"
    echo "virtme-ng:    $(vng --version 2>/dev/null)"
    # shellcheck disable=SC1091
    echo "distribution: $(. /etc/os-release && echo "$PRETTY_NAME")"
    echo "host CPUs:    $(nproc)"
} > results/versions.txt 2>&1
if [ $# -eq 0 ]; then
    for f in examples/tools/*.sh; do f=${f##*/}; set -- "$@" "${f%.sh}"; done
    for f in examples/*/run.sh; do [ -f "$f" ] || continue
        d=${f%/run.sh}; set -- "$@" "${d#examples/}"; done
fi
status=0
for ex in "$@"; do
    if [ -f "examples/tools/$ex.sh" ]; then script=examples/tools/$ex.sh; out=tools-$ex
    elif [ -f "examples/$ex/run.sh" ]; then script=examples/$ex/run.sh; out=$ex
    else echo "no such script: $ex" >&2; status=1; continue
    fi
    echo "== $ex" >&2
    if timeout 900 lab/vm.sh "sh $script" > "results/$out.txt" 2>"results/$out.log"; then
        echo "   ok" >&2
        rm -f "results/$out.log"
    else
        echo "   FAILED (see results/$out.txt and results/$out.log)" >&2
        status=1
    fi
done
exit $status
