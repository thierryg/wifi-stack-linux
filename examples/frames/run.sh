#!/bin/sh
# run.sh - reproduce the Chapter 8 frame captures in the lab VM.
#
# Boots the lab kernel (lab/wifi:7.3, Linux 7.3.8) under virtme-ng with
# mac80211_hwsim virtual radios, brings up a WPA3-SAE hostapd AP and a
# wpa_supplicant station, captures the air on a monitor radio, generates
# traffic and a deauth, and decodes representative frames with tshark.
#
# Results are streamed out with `tar` (bind mounts fail on the build host) and
# written to  results/frames-*.txt  plus a small sample pcapng under
# examples/frames/samples/ .  No host Wi-Fi is touched: all radios are virtual.
#
#   examples/frames/run.sh            # uses image $IMG (default lab/wifi:7.3)
#
# SPDX-License-Identifier: BSD-3-Clause
set -eu

IMG=${IMG:-lab/wifi:7.3}
CTR=wifi-frames-run
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../.." && pwd)
RESULTS="$REPO/results"
SAMPLES="$HERE/samples"
mkdir -p "$RESULTS" "$SAMPLES"

cleanup() { docker rm -f "$CTR" >/dev/null 2>&1 || true; }
trap cleanup EXIT

[ -r /dev/kvm ] && KVM="--device /dev/kvm" || KVM=""
echo "run.sh: image=$IMG kvm=${KVM:-none}"

cleanup
# $KVM is "--device /dev/kvm" or empty, so it must word-split here.
# shellcheck disable=SC2086
docker run -d --name "$CTR" $KVM "$IMG" sleep infinity >/dev/null
docker cp "$HERE/frames-lab.sh" "$CTR:/work/frames-lab.sh"

echo "run.sh: booting VM and capturing (about 1-2 minutes)..."
docker exec "$CTR" sh -c '
  cd /work
  vng --run /opt/kernel/bzImage --cpus 2 --memory 1G --rwdir /work \
      --user root --exec "sh /work/frames-lab.sh" 2>&1 \
    | grep -iE "\[frames\]|error|fatal|panic" || true
'

# stream the outputs out of the container with tar
echo "run.sh: collecting results"
docker exec "$CTR" tar -C /work/out -cf - . | tar -C "$RESULTS" -xf -

# move the sample pcapng into examples/frames/samples/ (keep <=200 KB)
if [ -f "$RESULTS/frames-sample.pcapng" ]; then
    mv -f "$RESULTS/frames-sample.pcapng" "$SAMPLES/frames-sample.pcapng"
fi
# rename the decoded text files to the results/frames-*.txt convention
for f in "$RESULTS"/frame-*.txt; do
    [ -e "$f" ] || continue
    b=$(basename "$f"); mv -f "$f" "$RESULTS/frames-${b#frame-}"
done

echo "run.sh: done"
echo "  results : $RESULTS/frames-*.txt"
echo "  sample  : $SAMPLES/frames-sample.pcapng"
ls -la "$SAMPLES/frames-sample.pcapng" 2>/dev/null || true
