# L29 trainer notes

**Timing.** 45 minutes: 10 to read the vulnerable parser and spot both bugs, 15
to add the fix, 10 to run and verify, 10 to discuss detection (fuzzing),
mitigation (IOMMU, signed images), and coordinated disclosure (D68).

**What the lab teaches.** The whole part lands here: the air-facing parser, the
bug class, the sandboxed proof, the fix. The harness's bounded buffer is the
"invalid-access hook"; the overflow fires at output offset 64 because the
malformed element claims 200 bytes into a 64-byte buffer.

**The two bugs.** The unbounded `memcpy`-style copy (overflow), and `p += 2 +
len` which can advance past the frame end (out-of-bounds read on the next
element). The one check closes both: `elen > OUT_SIZE or p + 2 + elen >
len(frame)`.

**Usual failures.**
- Clamping `elen` instead of rejecting: silently truncates and hides the attack;
  the exercise wants a clean rejection.
- Putting the check after the copy: too late, the overflow already fired.
- "Weaponizing to be sure": stop at the test case. A sandbox fault proves the
  class; an exploit is out of scope and unnecessary.

**Ethics beat.** Make the find-and-report boundary explicit: no working exploit,
no signature bypass, no running modified firmware. The deliverable is the located
bug and the fix.

**Answers.** `solution/audit.py` holds the fixed parser. Expected:
`vuln_overflow yes`, `overflow_offset 64`, `fixed_rejects_malformed yes`,
`fixed_parses_valid yes`, `valid_ids 3`.

**Start vs solution.** Start's `parse_fixed` has no check, so it overflows on the
malformed frame (`fixed_rejects_malformed no`) and FAILs. Solution passes.
