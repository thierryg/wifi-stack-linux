#!/bin/sh
# lab-run.sh - run a lab's solution and its check in the lab VM.
#
#   labs/common/lab-run.sh L08            solution/run.sh, then check.sh
#   labs/common/lab-run.sh L08 start      start/run.sh, then check.sh
#   labs/common/lab-run.sh L08 shell      interactive shell in the VM
#
# Results are copied to build/labs/LNN/. The exit status is check.sh's.
# SPDX-License-Identifier: BSD-3-Clause
set -eu
cd "$(dirname "$0")/../.."
id=${1:?usage: lab-run.sh LNN [solution|start|shell]} mode=${2:-solution}
image=${LAB_IMAGE:-wifi-course/lab:7.3}
dir=$(find labs -maxdepth 1 -type d -name "$id-*" | head -1)
[ -n "$dir" ] || { echo "no such lab: $id" >&2; exit 2; }
kvm=""
[ -w /dev/kvm ] && kvm="--device /dev/kvm"
mkdir -p "build/labs/$id"
pack() { tar cf - lab labs examples/auth/pki examples/capture/samples examples/frames/samples; }

if [ "$mode" = shell ]; then
    name=wifi-lab-$$
    trap 'docker rm -f "$name" >/dev/null 2>&1' EXIT
    # shellcheck disable=SC2086
    docker run -d --name "$name" $kvm "$image" sleep infinity >/dev/null
    pack | docker exec -i "$name" tar xf - -C /work
    docker exec -it -e VM_MEM=2G "$name" lab/vm.sh "export LAB=$dir OUT=/work/out; exec bash"
    exit
fi
# shellcheck disable=SC2086
pack | docker run --rm -i $kvm -e VM_MEM="${VM_MEM:-2G}" -e VM_CPUS="${VM_CPUS:-2}" "$image" sh -c '
    tar xf -; mkdir -p out
    timeout "$4" lab/vm.sh "export LAB=$1 OUT=/work/out; sh $1/$2/run.sh > out/run.log 2>&1; echo \$? > out/run.status
        dmesg | grep -E \"KASAN|BUG:|WARNING:|possible recursive|possible circular\" > out/dmesg-alerts.txt; dmesg > out/dmesg.txt
        sh $1/check.sh > out/check.log 2>&1; echo \$? > out/check.status" >out/vm.log 2>&1 || true
    tar cf - -C out .' lab-run "$dir" "$mode" "$id" "${LAB_TIMEOUT:-900}" | tar xf - -C "build/labs/$id"
out=build/labs/$id
[ -s "$out/check.log" ] || { echo "$id: the VM produced no check" >&2; tail -n 20 "$out/vm.log" "$out/run.log" 2>/dev/null >&2 || true; exit 1; }
sed "s/^/$id  /" "$out/check.log"
[ ! -s "$out/dmesg-alerts.txt" ] || { echo "$id  kernel alerts:"; cat "$out/dmesg-alerts.txt"; }
exit "$(cat "$out/check.status")"
