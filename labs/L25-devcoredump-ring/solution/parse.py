#!/usr/bin/env python3
"""Parse the synthetic devcoredump: recover the error table and the last
commands on the ring before the crash.

Writes two files:
  error.tsv    : error_code  line  pc        (one line)
  commands.tsv : index  opcode  group  seq    (oldest in-flight first)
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

    code, line, pc = struct.unpack("<III", secs[1])
    with open(sys.argv[2], "w") as f:
        f.write(f"0x{code:X}\t{line}\t0x{pc:X}\n")

    ring = secs[2]
    size, read_ptr, write_ptr, _ = struct.unpack_from("<HHHH", ring)
    entries = []
    base = 8
    i = read_ptr
    while i != write_ptr:                     # walk the ring, with wraparound
        cmd, grp, seq = struct.unpack_from("<BBH", ring, base + i * 4)
        entries.append((i, cmd, grp, seq))
        i = (i + 1) % size
    with open(sys.argv[3], "w") as f:
        for idx, cmd, grp, seq in entries:
            f.write(f"{idx}\t0x{cmd:02X}\t{grp}\t0x{seq:X}\n")


if __name__ == "__main__":
    main()
