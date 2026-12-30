#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-3-Clause
"""fw-emulate.py - run one firmware handler under Unicorn with a crafted input.

Static analysis stalls at ROM calls and hardware registers. Emulation lets you
drive a single handler - typically a command or frame-element parser - with a
chosen input and watch what it does, without touching the radio. This is how you
audit an air-reachable parser for bad length/bounds handling.

Scope: owned hardware, interoperability and security research. The goal is to
FIND and report a bug class, not to produce an exploit. Run:
    python3 -I fw-emulate.py SECTION.bin BASE HANDLER_ADDR --input cmd.bin

Needs Unicorn:  pip install unicorn   (ARM/ARM64/MIPS/x86; ARC/Xtensa are not
supported - emulate those in QEMU or Ghidra's p-code emulator instead).
"""
from __future__ import annotations
import argparse
import sys

# Scratch layout for the emulation sandbox (not the firmware's real map; we only
# need somewhere to place a stack and the input buffer).
STACK_BASE = 0x70000000
STACK_SIZE = 0x10000
INPUT_BASE = 0x71000000
INPUT_SIZE = 0x10000


def load_arch(name: str):
    import unicorn as uc
    import unicorn.arm_const as a
    table = {
        "arm": (uc.UC_ARCH_ARM, uc.UC_MODE_ARM, a.UC_ARM_REG_SP,
                a.UC_ARM_REG_R0, a.UC_ARM_REG_LR, a.UC_ARM_REG_PC),
        "thumb": (uc.UC_ARCH_ARM, uc.UC_MODE_THUMB, a.UC_ARM_REG_SP,
                  a.UC_ARM_REG_R0, a.UC_ARM_REG_LR, a.UC_ARM_REG_PC),
    }
    if name not in table:
        raise SystemExit(f"arch {name!r} not wired here; use arm or thumb, or "
                         "emulate in QEMU for MIPS/ARC/Xtensa.")
    return uc, table[name]


def main() -> int:
    ap = argparse.ArgumentParser(description="Emulate a firmware handler.")
    ap.add_argument("section")
    ap.add_argument("base", help="load address of the section, e.g. 0x900000")
    ap.add_argument("handler", help="handler entry address, e.g. 0x9012a0")
    ap.add_argument("--arch", default="thumb", choices=["arm", "thumb"])
    ap.add_argument("--input", help="file with the crafted command/frame bytes")
    ap.add_argument("--steps", type=int, default=20000,
                    help="max instructions before stopping")
    ap.add_argument("--trace", action="store_true", help="print each basic block")
    args = ap.parse_args()

    base = int(args.base, 0)
    handler = int(args.handler, 0)
    with open(args.section, "rb") as fh:
        code = fh.read()
    payload = b""
    if args.input:
        with open(args.input, "rb") as fh:
            payload = fh.read()

    try:
        uc, (arch, mode, SP, R0, LR, PC) = load_arch(args.arch)
    except ImportError:
        print("Unicorn not installed. `pip install unicorn`, then re-run.")
        print("For ARC/Xtensa cores, use QEMU user-mode or Ghidra's emulator.")
        return 3

    mu = uc.Uc(arch, mode)
    img_base = base & ~0xFFF
    img_size = (len(code) + (base - img_base) + 0xFFF) & ~0xFFF
    mu.mem_map(img_base, max(img_size, 0x1000))
    mu.mem_write(base, code)
    mu.mem_map(STACK_BASE, STACK_SIZE)
    mu.mem_map(INPUT_BASE, INPUT_SIZE)
    if payload:
        mu.mem_write(INPUT_BASE, payload[:INPUT_SIZE])

    mu.reg_write(SP, STACK_BASE + STACK_SIZE - 0x100)
    mu.reg_write(R0, INPUT_BASE)        # arg0 = pointer to the crafted input
    mu.reg_write(LR, 0xFFFFFFF0)        # sentinel return address to stop on

    faults = []

    def on_mem_fault(mu_, access, addr, size, value, _u):
        faults.append((access, addr, size))
        print(f"  !! invalid memory {access} at {addr:#x} size {size} "
              f"(pc={mu_.reg_read(PC):#x}) -- candidate out-of-bounds")
        return False  # stop

    if args.trace:
        def on_block(mu_, addr, size, _u):
            print(f"  block {addr:#x} (+{size})")
        mu.hook_add(uc.UC_HOOK_BLOCK, on_block)

    mu.hook_add(uc.UC_HOOK_MEM_READ_UNMAPPED | uc.UC_HOOK_MEM_WRITE_UNMAPPED
                | uc.UC_HOOK_MEM_FETCH_UNMAPPED, on_mem_fault)

    start = handler | (1 if args.arch == "thumb" else 0)
    print(f"emulating handler {handler:#x} ({args.arch}) with "
          f"{len(payload)} input bytes...")
    try:
        mu.emu_start(start, 0xFFFFFFF0, count=args.steps)
        print(f"  returned cleanly, r0={mu.reg_read(R0):#x}")
    except uc.UcError as e:
        print(f"  stopped: {e} at pc={mu.reg_read(PC):#x}")

    print()
    if faults:
        print(f"{len(faults)} out-of-bounds access(es) - inspect the length "
              "handling at that pc in Ghidra. If an attacker controls a length")
        print("field in the input and it reaches that access, that is the bug "
              "to report (with a bounds-check fix), not to exploit.")
    else:
        print("No out-of-bounds access on this input. Vary the length/count "
              "fields (differential testing) and re-run; a parser that")
        print("survives oversized and truncated elements is the goal.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
