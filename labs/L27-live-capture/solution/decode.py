#!/usr/bin/env python3
"""Decode a usbmon-style capture of the host/firmware interface.

Each data line carries the message bytes after '='. Direction comes from the
endpoint token (Bo = bulk OUT = command, Bi = bulk IN = event/notification).

Output one line per message:  idx  dir  opcode  group  seq  kind
"""
import struct
import sys


def decode_line(line):
    if line.startswith("#") or " = " not in line:
        return None
    left, hexpart = line.split(" = ", 1)
    tokens = left.split()
    ep = next((t for t in tokens if t[:2] in ("Bo", "Bi")), "")
    direction = "OUT" if ep.startswith("Bo") else "IN"
    data = bytes.fromhex(hexpart.replace(" ", "").strip())
    op, grp, seq = data[0], data[1], struct.unpack_from("<H", data, 2)[0]
    kind = "event" if seq & 0x8000 else "command"
    return direction, op, grp, seq, kind


def main():
    idx = 0
    with open(sys.argv[1]) as f:
        for line in f:
            r = decode_line(line)
            if r is None:
                continue
            direction, op, grp, seq, kind = r
            print(f"{idx}\t{direction}\t0x{op:02X}\t0x{grp:02X}\t"
                  f"0x{seq:04X}\t{kind}")
            idx += 1


if __name__ == "__main__":
    main()
