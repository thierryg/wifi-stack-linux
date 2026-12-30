#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-3-Clause
"""fw-archid.py - guess the CPU architecture and endianness of a firmware image.

You cannot disassemble without knowing the core. Wi-Fi MACs commonly use ARC,
Xtensa, ARM (Thumb) Cortex-M/R, or 8051. This script combines cheap heuristics
with an optional capstone probe, and always reminds you that the in-tree driver
names the real core and load address.

Scope: owned hardware, interoperability/security research. Run:
    python3 -I fw-archid.py SECTION.bin [--base 0x...]
"""
from __future__ import annotations
import argparse
import struct
import sys


def printable_ratio(data: bytes) -> float:
    if not data:
        return 0.0
    p = sum(1 for b in data if 0x20 <= b < 0x7f or b in (9, 10, 13))
    return p / len(data)


def vector_table_score(data: bytes, little: bool) -> float:
    """ARM Cortex-M images start with an initial SP then a reset vector; the
    first ~16 words are addresses with the Thumb bit set (odd). Reward that."""
    if len(data) < 64:
        return 0.0
    fmt = "<I" if little else ">I"
    odd = 0
    for i in range(1, 16):
        (word,) = struct.unpack_from(fmt, data, i * 4)
        if word & 1 and 0x08000000 <= (word & ~1) <= 0x60000000:
            odd += 1
    return odd / 15.0


def byte_pair_bias(data: bytes) -> tuple[float, float]:
    """Thumb code is dense in 16-bit halfwords; many ISAs align 32-bit words.
    Return (fraction of 0x00 in even positions, in odd positions) as a crude
    endianness tell for word-aligned code with small immediates."""
    even = sum(1 for i in range(0, len(data) - 1, 2) if data[i] == 0)
    odd = sum(1 for i in range(1, len(data), 2) if data[i] == 0)
    half = max(1, len(data) // 2)
    return even / half, odd / half


def capstone_probe(data: bytes, base: int) -> list[tuple[str, float]]:
    try:
        import capstone
    except ImportError:
        return []
    candidates = [
        ("arm-thumb-le", capstone.CS_ARCH_ARM,
         capstone.CS_MODE_THUMB | capstone.CS_MODE_LITTLE_ENDIAN),
        ("arm-le", capstone.CS_ARCH_ARM,
         capstone.CS_MODE_ARM | capstone.CS_MODE_LITTLE_ENDIAN),
        ("arm-be", capstone.CS_ARCH_ARM,
         capstone.CS_MODE_ARM | capstone.CS_MODE_BIG_ENDIAN),
        ("mips-le", capstone.CS_ARCH_MIPS,
         capstone.CS_MODE_MIPS32 | capstone.CS_MODE_LITTLE_ENDIAN),
        ("mips-be", capstone.CS_ARCH_MIPS,
         capstone.CS_MODE_MIPS32 | capstone.CS_MODE_BIG_ENDIAN),
    ]
    scores = []
    probe = data[:4096]
    for name, arch, mode in candidates:
        try:
            md = capstone.Cs(arch, mode)
        except capstone.CsError:
            continue
        count = valid = 0
        for ins in md.disasm(probe, base):
            count += 1
            if ins.mnemonic not in ("", "undefined"):
                valid += 1
        # coverage: how far disasm got before choking
        cover = (valid / count) if count else 0.0
        reached = sum(ins.size for ins in md.disasm(probe, base))
        scores.append((name, (reached / len(probe)) * cover))
    scores.sort(key=lambda s: s[1], reverse=True)
    return scores


def main() -> int:
    ap = argparse.ArgumentParser(description="Guess firmware CPU arch/endianness.")
    ap.add_argument("file")
    ap.add_argument("--base", default="0", help="load address, e.g. 0x900000")
    args = ap.parse_args()
    base = int(args.base, 0)

    with open(args.file, "rb") as fh:
        data = fh.read()
    if printable_ratio(data[:4096]) > 0.85:
        print("This section looks like text/strings, not code. Pick a "
              "high-entropy code section from fw-carve.py.")
    print(f"file: {args.file}  ({len(data)} bytes, base {base:#x})\n")

    cm_le = vector_table_score(data, little=True)
    cm_be = vector_table_score(data, little=False)
    even0, odd0 = byte_pair_bias(data[:65536])
    print("heuristics:")
    print(f"  Cortex-M vector table (LE): {cm_le:.2f}   (BE): {cm_be:.2f}")
    print(f"  zero-byte bias even/odd:    {even0:.2f}/{odd0:.2f}  "
          f"({'LE-leaning' if odd0 > even0 else 'BE-leaning' if even0 > odd0 else 'flat'})")

    probe = capstone_probe(data, base)
    if probe:
        print("\ncapstone linear-sweep coverage (higher = more plausible):")
        for name, score in probe[:5]:
            print(f"  {name:<14} {score:.3f}")
        best = probe[0][0]
    else:
        print("\n(capstone not installed: `pip install capstone` for a "
              "disassembly probe. ARC and Xtensa are not in capstone;")
        print("  use Ghidra with the community SLEIGH module for those.)")
        best = "cortex-m (LE)" if cm_le >= cm_be and cm_le > 0.3 else "unknown"

    print(f"\nbest guess: {best}")
    print("\nConfirm against the driver: it names the core and the load "
          "address it DMAs the image to. Heuristics only narrow the field;")
    print("for ARC/Xtensa cores, install the community SLEIGH processor in "
          "Ghidra before loading (fw-ghidra-load.sh).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
