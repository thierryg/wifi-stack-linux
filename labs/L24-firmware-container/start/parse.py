#!/usr/bin/env python3
"""Parse the SYNTHETIC TLV container. YOUR TASK: complete walk().

Print one line per record:   type  payload_offset  length  name

Rules you must honour:
  - check the 8-byte magic first
  - for each record read type (u32) and length (u32), then the value
  - NEVER read past the end of the buffer (refuse a truncated record)
  - advance to the next record by length rounded UP to a 4-byte boundary
"""
import struct
import sys

MAGIC = b"SYNTFW01"
NAMES = {1: "VERSION", 2: "CODE_A", 3: "CODE_B", 4: "CALIB", 5: "SIG"}


def walk(buf):
    if buf[:8] != MAGIC:
        raise ValueError("bad magic")
    off = 8
    # TODO: loop over every record. Read type and length at `off`, yield
    # (type, payload_offset, length), then advance past the value WITH
    # 4-byte alignment. Guard against reading past len(buf).
    t, n = struct.unpack_from("<II", buf, off)
    yield t, off + 8, n          # only the first record, and no alignment yet
    # end of stub


def main():
    with open(sys.argv[1], "rb") as f:
        buf = f.read()
    for t, off, n in walk(buf):
        print(f"{t}\t{off}\t{n}\t{NAMES.get(t, 'UNKNOWN')}")


if __name__ == "__main__":
    main()
