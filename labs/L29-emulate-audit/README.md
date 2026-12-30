# L29. Emulate a handler and audit a parser

**Goal.** Run a firmware-style parser in a tiny emulation harness, locate the
over-the-air buffer overflow, and prove a fix that rejects the malformed frame
while still parsing a valid one.

**Duration.** 45 minutes.

**Needs.** The lab VM with `python3` (pure Python; no Unicorn, no rebuild). No
hardware, no network. The parser and frames are **synthetic**.

## Legal and ethical frame

This lab teaches you to **find and report** a bug, never to weaponize it. You
produce a test case that proves a bug class in a sandbox and a fix; you do not
develop an exploit, bypass a signature, or run modified firmware on a device.
The audit target is a parser the lab provides. Basis: EU 2009/24/EC Art. 6; US
1201(f)/(j) and the triennial security-research exemption.

## Background

Module 27: the highest-value firmware code is the receive-side parser that runs
on frames from the air before authentication. `vuln_parser.py` is the audit
target from the slides: it walks information elements and copies each by a
length taken from the frame, with no bounds check, into a 64-byte buffer. The
harness (`harness.py`) gives the output a bounded region that faults on an
out-of-bounds write, the way Unicorn's invalid-access hook would on real
firmware. You feed a valid frame (to validate the harness) and a malformed one
(to trigger the bug).

## Steps

1. Read `vuln_parser.py` and find the two bugs (the unbounded copy and the
   advance that can pass the frame end).
2. Run the audit; see the vulnerable parser overflow at output offset 64.
3. In `start/audit.py`, complete `parse_fixed()`: raise `Rejected` when an
   element length exceeds the output size (`OUT_SIZE`) or runs past the frame,
   **before** the copy.
4. Run:

   ```sh
   labs/common/lab-run.sh L29 start      # your version: fix does not reject -> FAIL
   labs/common/lab-run.sh L29            # the reference solution: PASS
   ```

## Expected result

`$OUT/audit.tsv`:

```
vuln_overflow	yes
overflow_offset	64
fixed_rejects_malformed	yes
fixed_parses_valid	yes
valid_ids	3
```

The vulnerable parser overflows at offset 64; the fixed parser rejects the
malformed frame and still returns the three valid elements.

## Cleanup

None.

## Going further

- Add a fuzz loop: feed random frames to `parse_fixed` and confirm it never
  overflows, only rejects. This is the detection step from Module 27.
- Apply the same bug-class checklist to a real element parser in
  `net/mac80211` (SoftMAC), where you could write and send the upstream fix.
