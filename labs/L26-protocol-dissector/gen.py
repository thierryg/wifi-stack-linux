#!/usr/bin/env python3
"""Generate a SYNTHETIC host/firmware protocol capture. NOT real traffic.

Each captured frame on disk:
  dir      : u8    0 = host->fw (command), 1 = fw->host (event)
  wirelen  : u16   bytes of the message that follows
  message  : wirelen bytes

Message layout (modelled on iwlwifi cmdhdr.h, little-endian):
  cmd    : u8
  group  : u8
  seq    : u16    bit 15 set => fw-originated (event / notification)
  field4 : u16    command: length of the param;  event: status
  param  : u32    present when the command carries one

The capture includes a differential pair: two identical set-channel commands
that differ only in the channel (36 then 40), and one undocumented opcode.
"""
import struct
import sys

HOST, FW = 0, 1


def frame(direction, msg):
    return struct.pack("<BH", direction, len(msg)) + msg


def cmd(op, grp, seq, param=None):
    if param is None:
        return struct.pack("<BBHH", op, grp, seq, 0)
    return struct.pack("<BBHHI", op, grp, seq, 4, param)


def evt(op, grp, seq, status=0, payload=b""):
    return struct.pack("<BBHH", op, grp, seq | 0x8000, status) + payload


def build():
    out = bytearray()
    out += frame(HOST, cmd(0x04, 0x01, 0x0001, param=36))   # set-channel 36
    out += frame(FW,   evt(0x04, 0x01, 0x0001))             # response
    out += frame(HOST, cmd(0x04, 0x01, 0x0002, param=40))   # set-channel 40
    out += frame(FW,   evt(0x04, 0x01, 0x0002))             # response
    out += frame(HOST, cmd(0x0A, 0x01, 0x0003))             # scan (no param)
    out += frame(FW,   evt(0x12, 0x01, 0x0000, payload=b"\xde\xad\xbe\xef"))
    out += frame(HOST, cmd(0x7F, 0x02, 0x0004))             # undocumented
    return bytes(out)


if __name__ == "__main__":
    path = sys.argv[1] if len(sys.argv) > 1 else "capture.bin"
    with open(path, "wb") as f:
        f.write(build())
