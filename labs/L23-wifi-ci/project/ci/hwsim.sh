#!/bin/sh
# hwsim.sh - behavior tests on simulated radios. Outside the lab kernel, boot it
# with virtme-ng and share this directory with the guest; inside, run pytest.
# Leaves hwsim.xml and, for each failed test, its daemon logs in ci-logs/.
# SPDX-License-Identifier: BSD-3-Clause
set -eu
cd "$(dirname "$0")/.."
kernel=${KIMG_DIR:-/opt/kernel}
if [ "$(uname -r)" != "$(cat "$kernel/release")" ]; then
    kvm=""
    if [ ! -w /dev/kvm ]; then
        kvm=--disable-kvm
        echo "warning: no /dev/kvm, this will be slow" >&2
    fi
    rm -f hwsim.xml
    # shellcheck disable=SC2086
    vng --run "$kernel/bzImage" $kvm --cpus 2 --memory 1G --user root --rwdir "$PWD" \
        --exec "sh '$PWD/ci/hwsim.sh'"
    # The report must exist and be clean: a guest that never ran is a failure
    grep -q 'errors="0" failures="0"' hwsim.xml
    exit
fi
export PATH=/opt/venv/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin
export CI_LOGS="$PWD/ci-logs"
mkdir -p "$CI_LOGS"
for d in /run /var/log; do mountpoint -q "$d" || mount -t tmpfs tmpfs "$d"; done
[ -n "$(ls /sys/class/ieee80211 2>/dev/null)" ] || modprobe mac80211_hwsim radios=2
python3 -m pytest -p no:cacheprovider tests/test_hwsim.py --junitxml=hwsim.xml
