#!/usr/bin/env python3
"""Generate a SYNTHETIC firmware-like TLV container. NOT real vendor firmware.

Format (little-endian), modelled on the iwlwifi TLV style (fw/file.h):
  magic[8]      = b"SYNTFW01"
  then a stream of records, each:
      type   : u32
      length : u32            (bytes of value, not counting type/length)
      value  : length bytes
      pad     to a 4-byte boundary

Record types:
  1 VERSION       a version string
  2 CODE_IMAGE_A  first code image (synthetic bytes)
  3 CODE_IMAGE_B  second code image (multi-image, like ath10k)
  4 CALIBRATION   per-board data
  5 SIGNATURE     placeholder signature (analysis reads it, never forges it)
"""
import struct
import sys

MAGIC = b"SYNTFW01"
T_VERSION, T_CODE_A, T_CODE_B, T_CALIB, T_SIG = 1, 2, 3, 4, 5


def rec(t, value):
    out = struct.pack("<II", t, len(value)) + value
    pad = (-len(out)) % 4
    return out + b"\x00" * pad


def build():
    blob = bytearray(MAGIC)
    blob += rec(T_VERSION, b"SYN-FW 1.0")              # length 10 -> padded
    blob += rec(T_CODE_A, bytes(range(256)) * 2)        # 512 bytes
    blob += rec(T_CODE_B, bytes((i * 7) & 0xFF for i in range(300)))
    blob += rec(T_CALIB, b"\x10\x20\x30\x40" * 16)      # 64 bytes
    blob += rec(T_SIG, b"\xA5" * 48)                    # signature, last
    return bytes(blob)


if __name__ == "__main__":
    data = build()
    path = sys.argv[1] if len(sys.argv) > 1 else "fw.bin"
    with open(path, "wb") as f:
        f.write(data)
