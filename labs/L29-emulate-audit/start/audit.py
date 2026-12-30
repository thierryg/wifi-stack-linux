#!/usr/bin/env python3
"""Audit the vulnerable parser, then prove a fix. YOUR TASK: add the bounds
check to parse_fixed() so it REJECTS the malformed frame while still parsing
the valid one.

Writes audit.tsv (see README for the keys).
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from harness import BoundedBuf, Rejected, OUT_SIZE, try_overflow, is_rejected
import vuln_parser
import frames


def parse_fixed(frame):
    """Start as a copy of the vulnerable parser. TASK: add the missing check
    so an element length that exceeds the output size OR runs past the frame
    raises Rejected instead of overflowing."""
    out = BoundedBuf()
    ids = []
    p = 0
    while p < len(frame):
        eid = frame[p]
        elen = frame[p + 1]
        # TODO: raise Rejected(...) when elen > OUT_SIZE or
        #       p + 2 + elen > len(frame), BEFORE the copy.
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
