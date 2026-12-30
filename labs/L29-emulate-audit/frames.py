#!/usr/bin/env python3
"""Synthetic frames for the audit: one valid, one malformed."""


def valid_frame():
    """Three well-formed elements (ids 1, 2, 3), all within the 64-byte out."""
    f = bytearray()
    for eid, data in ((1, b"AAAA"), (2, b"BBBBBBBB"), (3, b"CCCC")):
        f += bytes([eid, len(data)]) + data
    return bytes(f)


def malformed_frame():
    """One element claiming 200 bytes: overflows the 64-byte output region."""
    return bytes([0x12, 200]) + b"\x41" * 200
