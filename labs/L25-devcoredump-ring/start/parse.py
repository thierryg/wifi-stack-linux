#!/usr/bin/env python3
"""Parse the synthetic devcoredump. YOUR TASK: complete the two gaps.

Writes:
  error.tsv    : error_code  line  pc
  commands.tsv : index  opcode  group  seq   (oldest in-flight first)
"""
import struct
import sys

MAGIC = b"SYNTDUMP"


def sections(buf):
    assert buf[:8] == MAGIC, "bad magic"
    off = 8
    while off + 8 <= len(buf):
        t, n = struct.unpack_from("<II", buf, off)
        p = off + 8
        if p + n > len(buf):
            raise ValueError("truncated section")
        yield t, buf[p:p + n]
        off = p + ((n + 3) & ~3)


def main():
    with open(sys.argv[1], "rb") as f:
        buf = f.read()
    secs = dict(sections(buf))

    # TASK 1: decode the ERROR_TABLE (section type 1): <III> code, line, pc
    code, line, pc = 0, 0, 0          # TODO: struct.unpack the real values
    with open(sys.argv[2], "w") as f:
        f.write(f"0x{code:X}\t{line}\t0x{pc:X}\n")

    ring = secs[2]
    size, read_ptr, write_ptr, _ = struct.unpack_from("<HHHH", ring)
    base = 8
    entries = []
    # TASK 2: walk the ring from read_ptr to write_ptr WITH wraparound
    # (step i = (i + 1) % size). Each entry at base + i*4 is <BBH>.
    with open(sys.argv[3], "w") as f:
        for idx, cmd, grp, seq in entries:
            f.write(f"{idx}\t0x{cmd:02X}\t{grp}\t0x{seq:X}\n")


if __name__ == "__main__":
    main()
