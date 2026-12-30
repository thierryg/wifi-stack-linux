# L25 trainer notes

**Timing.** 30 minutes: 10 to read the dump format and the alive-pointer idea,
15 to complete the two tasks, 5 to discuss the packet-number recovery hazard
from Module 25.

**What the lab teaches.** A crash dump is readable structure, not noise. The
ring wraparound is the one subtlety: `read_ptr` can be greater than `write_ptr`.

**Usual failures.**
- Walking `range(read_ptr, write_ptr)` directly: wrong (and empty) when the ring
  wrapped, because `read_ptr` (6) > `write_ptr` (2). The loop must step modulo
  size until `i == write_ptr`.
- Reading the entry at the wrong stride: entries are 4 bytes (`<BBH>`), and the
  first entry sits after the 8-byte ring header.
- Leaving the error decode as zeros (the start stub): the error criteria FAIL.

**Answers.** `solution/parse.py`. Error = `0xDEAD / 742 / 0x12ABC`. In-flight
commands = slots 6, 7, 0, 1; newest opcode `0x11`.

**Start vs solution.** Start prints `0x0 0 0x0` for the error and no commands,
failing all five criteria. Solution passes.
