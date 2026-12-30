#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-3-Clause
"""fw-carve.py - split a Wi-Fi firmware container into its sections.

Firmware files are rarely flat images: they are TLV or multi-image containers
with per-section load addresses. Recover that layout before disassembling.

Scope: analyze firmware for hardware you own, for interoperability, maintenance,
and security. The script reads a local blob and writes analysis about it; it
does not redistribute the firmware. Run it as:  python3 -I fw-carve.py FILE

The authoritative format is always the in-tree driver header
(e.g. drivers/net/wireless/intel/iwlwifi/fw/file.h). The profiles here cover the
common cases; when in doubt, read the header and extend PROFILES.
"""
from __future__ import annotations
import argparse
import math
import os
import struct
import sys

WINDOW = 1024  # entropy window in bytes


def shannon(data: bytes) -> float:
    if not data:
        return 0.0
    counts = [0] * 256
    for b in data:
        counts[b] += 1
    n = len(data)
    return -sum((c / n) * math.log2(c / n) for c in counts if c)


def entropy_profile(data: bytes) -> list[tuple[int, float]]:
    return [(off, shannon(data[off:off + WINDOW]))
            for off in range(0, len(data), WINDOW)]


# ---- container profiles ---------------------------------------------------

def carve_iwlwifi(data: bytes) -> list[dict]:
    """iwlwifi *.ucode: 'struct iwl_tlv_ucode_header' then type/len TLVs.
    Header = u32 zero, char human[64], u32 ver, u32 build, u64 ignore, then
    TLVs of {le32 type, le32 length, payload} padded to 4 bytes (fw/file.h)."""
    if len(data) < 80 or data[:4] != b"\x00\x00\x00\x00":
        raise ValueError("no iwlwifi zero-magic header")
    human = data[4:68].split(b"\x00", 1)[0].decode("latin1", "replace")
    secs = []
    off = 84  # 4 + 64 + 4 + 4 + 8  (struct iwl_tlv_ucode_header; v0 differs)
    idx = 0
    while off + 8 <= len(data):
        t, length = struct.unpack_from("<II", data, off)
        off += 8
        if length == 0 or off + length > len(data) or length > len(data):
            break
        idx += 1
        secs.append({"index": idx, "offset": off, "size": length,
                     "tag": f"TLV-{t}", "load_addr": None,
                     "note": human if idx == 1 else ""})
        off += (length + 3) & ~3
    if not secs:
        raise ValueError("header matched but no TLVs parsed")
    return secs


def carve_ath10k_ie(data: bytes) -> list[dict]:
    """ath10k firmware-N.bin / board-2.bin: magic 'QCA-ATH10K' (or
    'ATH10K FW') then {le32 id, le32 len, payload} IEs (ath10k hw.h/core.c)."""
    for magic in (b"QCA-ATH10K\x00", b"ATH10K FW\x00\x00"):
        if data.startswith(magic):
            off = len(magic)
            break
    else:
        raise ValueError("no ath10k IE magic")
    secs = []
    idx = 0
    while off + 8 <= len(data):
        ie_id, length = struct.unpack_from("<II", data, off)
        off += 8
        if off + length > len(data):
            break
        idx += 1
        secs.append({"index": idx, "offset": off, "size": length,
                     "tag": f"IE-{ie_id}", "load_addr": None, "note": ""})
        off += (length + 3) & ~3
    if not secs:
        raise ValueError("ath10k magic matched but no IEs parsed")
    return secs


def carve_generic(data: bytes) -> list[dict]:
    """No known header: split on entropy transitions between low-entropy
    (headers/tables) and high-entropy (code/compressed) runs."""
    prof = entropy_profile(data)
    secs = []
    start = 0
    idx = 0

    def flush(end: int, high: bool):
        nonlocal idx
        if end - start < WINDOW:
            return
        idx_local = idx + 1
        secs.append({"index": idx_local, "offset": start, "size": end - start,
                     "tag": "high-entropy" if high else "low-entropy",
                     "load_addr": None,
                     "note": "code or compressed" if high else "header/table/strings"})

    prev_high = prof[0][1] > 6.5 if prof else False
    for off, ent in prof:
        high = ent > 6.5
        if high != prev_high:
            flush(off, prev_high)
            idx += 1
            start = off
            prev_high = high
    flush(len(data), prev_high)
    if not secs:
        secs = [{"index": 1, "offset": 0, "size": len(data), "tag": "whole",
                 "load_addr": None, "note": ""}]
    return secs


PROFILES = {
    "iwlwifi": carve_iwlwifi,
    "ath10k": carve_ath10k_ie,
    "generic": carve_generic,
}


def auto_profile(data: bytes):
    for name in ("iwlwifi", "ath10k"):
        try:
            return name, PROFILES[name](data)
        except ValueError:
            continue
    return "generic", carve_generic(data)


def run_binwalk(path: str) -> None:
    from shutil import which
    if which("binwalk") is None:
        print("  (binwalk not installed; skipping signature scan)")
        return
    import subprocess
    print("  binwalk signature scan:")
    try:
        out = subprocess.run(["binwalk", "--", path], capture_output=True,
                             text=True, timeout=120)
        for line in out.stdout.splitlines()[3:23]:
            print("   ", line)
    except (subprocess.SubprocessError, OSError) as e:
        print("   (binwalk failed:", e, ")")


def main() -> int:
    ap = argparse.ArgumentParser(description="Carve a Wi-Fi firmware container.")
    ap.add_argument("file")
    ap.add_argument("--profile", choices=sorted(PROFILES) + ["auto"],
                    default="auto")
    ap.add_argument("-o", "--out", help="directory to write carved sections")
    ap.add_argument("--binwalk", action="store_true",
                    help="also run a binwalk signature scan if available")
    args = ap.parse_args()

    with open(args.file, "rb") as fh:
        data = fh.read()
    print(f"file: {args.file}  ({len(data)} bytes)")
    whole_ent = shannon(data)
    print(f"overall entropy: {whole_ent:.2f} bits/byte", end="  ")
    print("(flat high ~7.9 => compressed/encrypted; blocky => headered)")

    if args.profile == "auto":
        prof, secs = auto_profile(data)
    else:
        prof, secs = args.profile, PROFILES[args.profile](data)
    print(f"profile: {prof}\n")

    print(f"{'idx':>3} {'offset':>10} {'size':>10} {'ent':>5}  tag / note")
    for s in secs:
        chunk = data[s["offset"]:s["offset"] + s["size"]]
        ent = shannon(chunk[:65536])
        flag = ""
        if s["size"] < 4096 and ent < 5.0:
            flag = " [looks like a header/patch]"
        note = (s["note"] + flag).strip()
        print(f"{s['index']:>3} {s['offset']:>#10x} {s['size']:>10} "
              f"{ent:>5.2f}  {s['tag']}{'  ' + note if note else ''}")
        if args.out:
            os.makedirs(args.out, exist_ok=True)
            name = f"{s['index']:04d}-{s['tag'].replace(' ', '_')}.bin"
            with open(os.path.join(args.out, name), "wb") as of:
                of.write(chunk)
    if args.out:
        print(f"\nsections written to {args.out}/")
    if args.binwalk:
        print()
        run_binwalk(args.file)
    print("\nNext: fw-archid.py on a high-entropy/code section, then "
          "fw-ghidra-load.sh at its load address (from the driver header).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
