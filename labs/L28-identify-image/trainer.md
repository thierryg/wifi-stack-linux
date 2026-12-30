# L28 trainer notes

**Timing.** 45 minutes: 15 on identification theory (reset vector, load address,
decode fit), 20 to complete the script, 10 to discuss SLEIGH and the exotic
cores that need a community module.

**What the lab teaches.** Identification is the first and most consequential
step; a wrong base makes every pointer dangle. The dispatch table turns a blob
into named handlers and points at the audit target for L29.

**Usual failures.**
- Not clearing the Thumb bit: `entry` ends in 1, which is not an instruction
  address.
- Page-basing with the wrong mask: `~0xFFF` gives `0x08000000`; using `~0xFF`
  would give `0x08000100`.
- Reading the dispatch count or entries at the wrong offset: `count` is at
  `marker + 4`, entries start at `marker + 8`, each 8 bytes.

**Capstone note.** The lab is pure Python on purpose (no image rebuild). On a
real image you would disassemble with capstone or Ghidra; `python3-capstone`
exists in Debian if you want to extend the lab, but it is not required here.

**Answers.** `solution/identify.py`. Expected: entry `0x08000100`, load
`0x08000000`, three dispatch entries, opcode `0x12` → `0x08000280`.

**Start vs solution.** Start writes zeros for entry/load_addr and no dispatch
rows, failing the criteria. Solution passes.
