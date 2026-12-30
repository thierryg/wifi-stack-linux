# L24 trainer notes

**Timing.** 30 minutes: 5 to read the format, 15 to complete the walker, 10 to
discuss alignment and the defensive length check.

**What the lab teaches.** A firmware file is a container; you carve sections
before any disassembly. The one defensive line, refusing a record that runs
past the buffer, is the same check whose absence is the Module 27 bug class.

**Usual failures.**
- Forgetting the 4-byte alignment on advance: the second record's offset is
  wrong and everything after drifts. The VERSION value is 10 bytes, padded to
  12, so this bug shows immediately.
- Advancing by `length` only (not `header + length`): infinite or overlapping
  records.
- Not guarding `payload + n > len(buf)`: on a truncated file the parser reads
  past the end. The check does not force a truncated input, but stress it in
  discussion.

**Answers.** The completed `walk()` is in `solution/parse.py`. Expected
offsets: VERSION 16/10, CODE_A 36/512, CODE_B 556/300, CALIB 864/64, SIG 936/48;
file size 984.

**Start vs solution.** `lab-run.sh L24 start` prints one record and FAILs
(five expected). `lab-run.sh L24` prints all five and PASSes.
