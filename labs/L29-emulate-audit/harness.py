#!/usr/bin/env python3
"""A tiny emulation harness: a bounded output region that faults on an
out-of-bounds write, standing in for Unicorn's invalid-access hook.

No external emulator is needed; the point is to observe the overflow the
moment it happens, exactly as a memory hook would on real firmware.
"""

OUT_SIZE = 64


class Overflow(Exception):
    """Raised when a handler writes past the output region (the bug firing)."""
    def __init__(self, offset):
        super().__init__(f"write past output buffer at offset {offset}")
        self.offset = offset


class Rejected(Exception):
    """Raised by a FIXED parser when it refuses a malformed frame."""


class BoundedBuf:
    """A fixed-size buffer. Writing out of range raises Overflow(offset)."""
    def __init__(self, size=OUT_SIZE):
        self.size = size
        self.data = bytearray(size)

    def __setitem__(self, i, value):
        if i < 0 or i >= self.size:
            raise Overflow(i)
        self.data[i] = value


def try_overflow(parse, frame):
    """Run parse(frame); return (overflowed, offset)."""
    try:
        parse(frame)
        return False, -1
    except Overflow as e:
        return True, e.offset


def is_rejected(parse, frame):
    """True only if parse rejects the frame cleanly (not by overflowing)."""
    try:
        parse(frame)
        return False
    except Rejected:
        return True
    except Overflow:
        return False
