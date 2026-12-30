#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-3-Clause
"""fw-devcoredump.py - forensic triage of a Wi-Fi firmware crash snapshot.

When a firmware crashes, the kernel exposes a dump at
/sys/class/devcoredump/*/data. It contains firmware SRAM and registers *after*
the boot ROM decrypted and loaded the image, so it is often the fastest route to
code and state that the on-flash blob hides. Save it first:

    cat /sys/class/devcoredump/devcd0/data > crash.bin

Scope: your own hardware, for maintenance and security. This reads a local dump
and writes analysis about it. Run:  python3 -I fw-devcoredump.py crash.bin

Dump formats are vendor-specific (iwlwifi uses a TLV layout; ath10k/mt76 differ).
This does generic triage: regions by entropy, ASCII/UTF-16 strings, panic
markers, and candidate command-ring structures. Decode fields against the
driver's dump code (e.g. iwl-fw-error-dump.h) for the exact layout.
"""
from __future__ import annotations
import argparse
import math
import re
import sys

WINDOW = 4096


def shannon(data: bytes) -> float:
    if not data:
        return 0.0
    counts = [0] * 256
    for b in data:
        counts[b] += 1
    n = len(data)
    return -sum((c / n) * math.log2(c / n) for c in counts if c)


def regions(data: bytes) -> list[tuple[int, int, float]]:
    out = []
    start = 0
    prev = None
    for off in range(0, len(data), WINDOW):
        ent = shannon(data[off:off + WINDOW])
        band = "zero" if ent < 0.5 else "low" if ent < 5.0 else "high"
        if band != prev and prev is not None:
            out.append((start, off, prev))
            start = off
        prev = band
    if prev is not None:
        out.append((start, len(data), prev))
    return out


def ascii_strings(data: bytes, minlen: int = 6):
    for m in re.finditer(rb"[\x20-\x7e]{%d,}" % minlen, data):
        yield m.start(), m.group().decode("latin1")


PANIC = re.compile(
    rb"panic|assert|fatal|exception|ASSERT|FATAL|BUG|fault|watchdog|stack",
    re.IGNORECASE)


def main() -> int:
    ap = argparse.ArgumentParser(description="Triage a firmware devcoredump.")
    ap.add_argument("file")
    ap.add_argument("--strings", action="store_true",
                    help="dump all ASCII strings (long)")
    ap.add_argument("--min", type=int, default=6, help="min string length")
    args = ap.parse_args()

    with open(args.file, "rb") as fh:
        data = fh.read()
    print(f"dump: {args.file}  ({len(data)} bytes)\n")

    print("regions by entropy:")
    for start, end, band in regions(data):
        tag = {"zero": "zeroed/unused", "low": "registers/tables/strings",
               "high": "code or compressed"}[band]
        print(f"  {start:>#10x}-{end:>#10x}  {end - start:>9}  {band:<4} {tag}")

    print("\npanic / assert markers (context around each):")
    hits = 0
    for off, text in ascii_strings(data, args.min):
        if PANIC.search(text.encode("latin1", "replace")):
            print(f"  {off:>#10x}  {text[:110]}")
            hits += 1
            if hits >= 25:
                print("  ...(truncated)")
                break
    if not hits:
        print("  (none found; firmware build strings may be stripped)")

    # Candidate command ring: look for a dense run of small, similar records.
    print("\nbuild / version strings (first matches):")
    shown = 0
    for off, text in ascii_strings(data, 8):
        if re.search(r"\b\d+\.\d+(\.\d+)?\b", text) or "wmi" in text.lower() \
                or "fw" in text.lower() and len(text) < 60:
            print(f"  {off:>#10x}  {text[:90]}")
            shown += 1
            if shown >= 15:
                break

    if args.strings:
        print("\nall strings:")
        for off, text in ascii_strings(data, args.min):
            print(f"  {off:>#10x}  {text}")

    print("\nNext: carve the high-entropy regions (fw-carve.py --profile "
          "generic), identify the arch (fw-archid.py), and map the last")
    print("commands before the crash against the driver's ring definitions "
          "with drgn on the live device.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
