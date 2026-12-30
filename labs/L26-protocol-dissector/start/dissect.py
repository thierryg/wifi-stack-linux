#!/usr/bin/env python3
"""Dissect the synthetic capture. YOUR TASK: complete dissect().

Output one line per frame:  idx  dir  opcode  group  seq  kind  param

A frame is an event when bit 15 of seq is set, otherwise a command.
A command that carries a param has it as a u32 at offset 6 of the message.
"""
import struct
import sys


def frames(buf):
    off = 0
    while off + 3 <= len(buf):
        direction, wirelen = struct.unpack_from("<BH", buf, off)
        msg = buf[off + 3:off + 3 + wirelen]
        off += 3 + wirelen
        yield direction, msg


def dissect(msg):
    op, grp, seq, field4 = struct.unpack_from("<BBHH", msg)
    # TODO: set kind from bit 15 of seq; recover param (u32 at offset 6)
    # for commands that are long enough, else "-".
    kind = "?"
    param = "-"
    return op, grp, seq, kind, param


def main():
    with open(sys.argv[1], "rb") as f:
        buf = f.read()
    for idx, (direction, msg) in enumerate(frames(buf)):
        op, grp, seq, kind, param = dissect(msg)
        print(f"{idx}\t{direction}\t0x{op:02X}\t0x{grp:02X}\t"
              f"0x{seq:04X}\t{kind}\t{param}")


if __name__ == "__main__":
    main()
