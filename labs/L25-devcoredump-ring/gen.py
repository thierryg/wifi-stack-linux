#!/usr/bin/env python3
"""Generate a SYNTHETIC devcoredump with a command-ring snapshot.

NOT a real firmware dump. Models the idea from Module 25: on a crash the
driver captures firmware state (dev_coredumpsg), including the command ring
and an error table whose address the alive notification gave it.

Format (little-endian):
  magic[8] = b"SYNTDUMP"
  then TLV sections (type u32, length u32, value, padded to 4 bytes):
    type 1 ERROR_TABLE : <III> = error_code, line, pc
    type 2 CMD_RING    : header <HHHH> = size, read_ptr, write_ptr, reserved
                         then `size` entries, each <BBH> = cmd, group, seq

The ring wraps: the in-flight commands run from read_ptr to write_ptr,
stepping modulo size. Here size=8, read_ptr=6, write_ptr=2, so the last
commands before the crash are slots 6, 7, 0, 1.
"""
import struct
import sys

MAGIC = b"SYNTDUMP"
SIZE, READ, WRITE = 8, 6, 2
ERR_CODE, ERR_LINE, ERR_PC = 0xDEAD, 742, 0x00012ABC


def rec(t, value):
    out = struct.pack("<II", t, len(value)) + value
    return out + b"\x00" * ((-len(out)) % 4)


def build():
    blob = bytearray(MAGIC)
    blob += rec(1, struct.pack("<III", ERR_CODE, ERR_LINE, ERR_PC))
    ring = struct.pack("<HHHH", SIZE, READ, WRITE, 0)
    for i in range(SIZE):
        ring += struct.pack("<BBH", 0x10 + i, 1, 0x100 + i)
    blob += rec(2, ring)
    return bytes(blob)


if __name__ == "__main__":
    path = sys.argv[1] if len(sys.argv) > 1 else "dump.bin"
    with open(path, "wb") as f:
        f.write(build())
