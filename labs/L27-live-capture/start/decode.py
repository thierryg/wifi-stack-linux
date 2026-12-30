#!/usr/bin/env python3
"""Decode a usbmon-style capture. YOUR TASK: complete decode_line().

Output one line per message:  idx  dir  opcode  group  seq  kind

Direction: endpoint token Bo = bulk OUT = command, Bi = bulk IN = event.
Message bytes follow '='. kind is event when bit 15 of seq is set.
"""
import struct
import sys


def decode_line(line):
    if line.startswith("#") or " = " not in line:
        return None
    left, hexpart = line.split(" = ", 1)
    tokens = left.split()
    # TODO: find the endpoint token (starts with "Bo" or "Bi") and set
    # direction; convert hexpart to bytes; parse op, grp, seq; set kind.
    direction = "?"
    op, grp, seq, kind = 0, 0, 0, "?"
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
