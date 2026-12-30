#!/usr/bin/env python3
"""Identify a synthetic Cortex-M image. YOUR TASK: fill the gaps.

Writes image.tsv (see README for the exact keys).
"""
import struct
import sys


def main():
    with open(sys.argv[1], "rb") as f:
        buf = f.read()

    # The first two words of a Cortex-M image are the initial stack pointer
    # and the reset vector (entry point, with the Thumb bit set).
    initial_sp, reset_vector = struct.unpack_from("<II", buf, 0)
    # TODO: entry = reset vector with the Thumb bit (bit 0) cleared
    entry = 0
    # TODO: load_addr = the 4 KB page base of the vector table
    load_addr = 0

    # TODO: find the b"DISP" marker, read count (u32), then `count` entries,
    # each <II> = opcode, handler_addr.
    count = 0
    entries = []

    with open(sys.argv[2], "w") as f:
        f.write(f"endianness\tlittle\n")
        f.write(f"initial_sp\t0x{initial_sp:08X}\n")
        f.write(f"reset_vector\t0x{reset_vector:08X}\n")
        f.write(f"entry\t0x{entry:08X}\n")
        f.write(f"load_addr\t0x{load_addr:08X}\n")
        f.write(f"dispatch_count\t{count}\n")
        for op, addr in entries:
            f.write(f"disp\t0x{op:02X}\t0x{addr:08X}\n")


if __name__ == "__main__":
    main()
