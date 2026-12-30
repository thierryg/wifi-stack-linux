#!/usr/bin/env python3
"""The audit target: a deliberately vulnerable element parser.

It mirrors the C on Module 27's slide:

    void parse_ie(const u8 *frame, u16 frame_len) {
        u8 out[64];
        while (p < frame + frame_len) {
            u8 id = p[0], len = p[1];
            memcpy(out, p + 2, len);   // BUG: len up to 255, out is 64
            p += 2 + len;              // and this can run past frame_len
        }
    }

Two bugs: the copy is not bounded by the output size, and the advance can
step past the frame. DO NOT "fix" this file; it is the thing you audit.
"""
from harness import BoundedBuf


def parse(frame):
    out = BoundedBuf()          # 64-byte output region, faults on overflow
    ids = []
    p = 0
    while p < len(frame):
        eid = frame[p]
        elen = frame[p + 1]
        for i in range(elen):           # unbounded copy: the bug
            out[i] = frame[p + 2 + i]
        ids.append(eid)
        p += 2 + elen
    return ids
