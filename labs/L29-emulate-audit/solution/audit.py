#!/usr/bin/env python3
"""Audit the vulnerable parser, then prove a fix.

Writes audit.tsv:
  vuln_overflow            yes/no
  overflow_offset          N
  fixed_rejects_malformed  yes/no
  fixed_parses_valid       yes/no
  valid_ids                count
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from harness import BoundedBuf, Rejected, OUT_SIZE, try_overflow, is_rejected
import vuln_parser
import frames


def parse_fixed(frame):
    """The fix: validate every length against the output size and the frame
    remaining before copying or advancing."""
    out = BoundedBuf()
    ids = []
    p = 0
    while p < len(frame):
        if p + 2 > len(frame):
            raise Rejected("truncated element header")
        eid = frame[p]
        elen = frame[p + 1]
        if elen > OUT_SIZE or p + 2 + elen > len(frame):   # the missing check
            raise Rejected("element length out of bounds")
        for i in range(elen):
            out[i] = frame[p + 2 + i]
        ids.append(eid)
        p += 2 + elen
    return ids


def main():
    valid = frames.valid_frame()
    bad = frames.malformed_frame()

    overflowed, offset = try_overflow(vuln_parser.parse, bad)
    rejects = is_rejected(parse_fixed, bad)
    try:
        ids = parse_fixed(valid)
        parses_valid = True
    except Exception:
        ids, parses_valid = [], False

    with open(sys.argv[1], "w") as f:
        f.write(f"vuln_overflow\t{'yes' if overflowed else 'no'}\n")
        f.write(f"overflow_offset\t{offset}\n")
        f.write(f"fixed_rejects_malformed\t{'yes' if rejects else 'no'}\n")
        f.write(f"fixed_parses_valid\t{'yes' if parses_valid else 'no'}\n")
        f.write(f"valid_ids\t{len(ids)}\n")


if __name__ == "__main__":
    main()
