#!/usr/bin/env python3
"""Generate a SYNTHETIC bare-metal firmware image, Cortex-M shaped.
NOT real firmware. Little-endian.

Layout (loads at LOAD = 0x08000000):
  offset 0x00  initial stack pointer   = 0x20002000  (points to RAM)
  offset 0x04  reset vector            = 0x08000101  (code + Thumb bit)
  offset 0x08  a few more vectors
  ...          filler (stand-in code)
  marker b"DISP", then:
      count : u32
      count entries, each <II> = opcode, handler_addr
  rodata string: a version tag
"""
import struct
import sys

LOAD = 0x08000000
DISP_OFF = 0x40
ENTRIES = [(0x04, LOAD + 0x200), (0x0A, LOAD + 0x240), (0x12, LOAD + 0x280)]


def build():
    img = bytearray(DISP_OFF)
    struct.pack_into("<I", img, 0x00, 0x20002000)        # initial SP
    struct.pack_into("<I", img, 0x04, 0x08000101)        # reset vector
    struct.pack_into("<I", img, 0x08, 0x08000111)        # NMI
    struct.pack_into("<I", img, 0x0C, 0x08000121)        # HardFault
    img[0x10:0x40] = bytes((i * 3) & 0xFF for i in range(0x30))  # filler

    img += b"DISP"
    img += struct.pack("<I", len(ENTRIES))
    for op, addr in ENTRIES:
        img += struct.pack("<II", op, addr)
    img += b"SYNTH-CORE v1\x00"
    return bytes(img)


if __name__ == "__main__":
    path = sys.argv[1] if len(sys.argv) > 1 else "image.bin"
    with open(path, "wb") as f:
        f.write(build())
