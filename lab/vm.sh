#!/bin/sh
# vm.sh - run a command inside the lab kernel, booted under QEMU/KVM.
#
#   lab/vm.sh [-q "extra qemu options"] [-a "extra kernel parameters"] COMMAND...
#
# virtme-ng boots $KIMG_DIR/bzImage with the container's own root file system
# (shared read-only, with /tmp and /work writable) so the guest sees exactly the
# same tools and the same /work tree as the container. The command's output
# goes to stdout; the guest's exit status is returned. The guest has no real
# Wi-Fi hardware: lab/wifi-env.sh creates virtual radios in it with
# mac80211_hwsim.
# SPDX-License-Identifier: BSD-3-Clause
set -eu
KIMG_DIR=${KIMG_DIR:-/opt/kernel}
qemu=""
append=""
while [ $# -gt 0 ]; do
    case $1 in
        -q) qemu=$2; shift 2 ;;
        -a) append=$2; shift 2 ;;
        *) break ;;
    esac
done
kvm="--disable-kvm"
[ -w /dev/kvm ] && kvm=""
# shellcheck disable=SC2086
exec vng --run "$KIMG_DIR/bzImage" $kvm --cpus "${VM_CPUS:-2}" --memory "${VM_MEM:-1G}" \
    --rwdir /work --user root \
    ${qemu:+--qemu-opts="$qemu"} ${append:+--append "$append"} --exec "$*"
