#!/usr/bin/env python3
"""Identify a synthetic Cortex-M image and recover its dispatch table.

Writes image.tsv:
  key    value          (endianness, initial_sp, reset_vector, entry, load_addr,
                          dispatch_count)
  disp   opcode  addr   (one per dispatch entry)
"""
import struct
import sys


def main():
    with open(sys.argv[1], "rb") as f:
        buf = f.read()

    initial_sp, reset_vector = struct.unpack_from("<II", buf, 0)
    entry = reset_vector & ~1                 # clear the Thumb bit
    load_addr = reset_vector & ~0xFFF         # 4 KB page base of the vector table

    off = buf.find(b"DISP")
    assert off >= 0, "no dispatch marker"
    count = struct.unpack_from("<I", buf, off + 4)[0]
    entries = []
    base = off + 8
    for i in range(count):
        op, addr = struct.unpack_from("<II", buf, base + i * 8)
        entries.append((op, addr))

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
