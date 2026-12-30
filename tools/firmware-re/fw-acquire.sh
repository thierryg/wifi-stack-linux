#!/bin/sh
# SPDX-License-Identifier: BSD-3-Clause
# fw-acquire.sh - copy a Wi-Fi firmware for analysis and record its provenance.
#
# Scope: only firmware for hardware you own or are authorized to assess, for
# interoperability, maintenance, and security research. The copy stays local;
# do not redistribute it. See tools/firmware-re/README.md.
#
# Usage: fw-acquire.sh <firmware-path> [netdev] [out-dir]
#   firmware-path  file under /lib/firmware (or anywhere) to analyze
#   netdev         optional interface (e.g. wlan0) for ethtool/dmesg provenance
#   out-dir        work directory (default: ./fw-work)
set -eu

fw=${1:?usage: fw-acquire.sh <firmware-path> [netdev] [out-dir]}
dev=${2:-}
out=${3:-./fw-work}

[ -f "$fw" ] || { echo "not a file: $fw" >&2; exit 1; }
mkdir -p "$out"
base=$(basename "$fw")
cp -p -- "$fw" "$out/$base"

manifest="$out/$base.provenance.txt"
{
	echo "# firmware provenance"
	echo "captured_utc: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
	echo "source_path:  $fw"
	echo "size_bytes:   $(wc -c < "$fw")"
	for h in sha256 sha1 md5; do
		if command -v "${h}sum" >/dev/null 2>&1; then
			echo "$h: $(${h}sum "$fw" | cut -d' ' -f1)"
		fi
	done
	echo
	if [ -n "$dev" ]; then
		echo "# running driver (ethtool -i $dev)"
		ethtool -i "$dev" 2>&1 | sed 's/^/  /' || echo "  (ethtool unavailable)"
		echo
		echo "# kernel firmware-load lines (dmesg)"
		dmesg 2>/dev/null | grep -iE "firmware|ucode|api_ver|wmi|board|loaded" \
			| grep -iE "${dev}|iwlwifi|ath1[012]k|mt79|brcmf|wil|rtw" \
			| tail -40 | sed 's/^/  /' || echo "  (need root for dmesg)"
		echo
	fi
	echo "# note"
	echo "  The file on disk may be only a boot patch; the bulk of the code can"
	echo "  live in on-die ROM. If this image is encrypted or signed, recover the"
	echo "  decrypted image from runtime with fw-devcoredump.py, not from this file."
} > "$manifest"

echo "copied:     $out/$base"
echo "provenance: $manifest"
grep -E '^(sha256|size_bytes):' "$manifest" | sed 's/^/  /'
