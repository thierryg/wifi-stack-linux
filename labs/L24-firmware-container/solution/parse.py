#!/usr/bin/env python3
"""Parse the SYNTHETIC TLV container and print one line per record:

    type  payload_offset  length  name

The whole point is the defensive walk: never read past the buffer, and
advance by length rounded up to a 4-byte boundary.
"""
import struct
import sys

MAGIC = b"SYNTFW01"
NAMES = {1: "VERSION", 2: "CODE_A", 3: "CODE_B", 4: "CALIB", 5: "SIG"}


def walk(buf):
    if buf[:8] != MAGIC:
        raise ValueError("bad magic")
    off = 8
    while off + 8 <= len(buf):
        t, n = struct.unpack_from("<II", buf, off)
        payload = off + 8
        if payload + n > len(buf):          # defensive: refuse truncated TLV
            raise ValueError("truncated record")
        yield t, payload, n
        off = payload + ((n + 3) & ~3)       # 4-byte alignment


def main():
    with open(sys.argv[1], "rb") as f:
        buf = f.read()
    for t, off, n in walk(buf):
        print(f"{t}\t{off}\t{n}\t{NAMES.get(t, 'UNKNOWN')}")


if __name__ == "__main__":
    main()
