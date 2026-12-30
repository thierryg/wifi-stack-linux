# L26 trainer notes

**Timing.** 45 minutes: 10 to read the field map (I17) and the capture format,
20 to write the dissector, 15 to run the differential by hand (diff frames 0 and
2) and discuss endianness and the unsolicited bit.

**What the lab teaches.** A dissector is the field map made executable, and the
differential pair proves which field is the channel without any documentation.
Bit 15 of the sequence separates events from commands.

**Usual failures.**
- Testing `seq == 0x8000` instead of `seq & 0x8000`: only the notification
  (frame 5) is then labelled an event, not the responses (frames 1, 3).
- Reading `param` from the wrong offset: it is after cmd(1)+group(1)+seq(2)+
  field4(2) = offset 6, and only present when the message is at least 10 bytes.
- Big-endian confusion: all multi-byte fields are little-endian.

**Answers.** `solution/dissect.py`. Four commands (frames 0,2,4,6), three
events (1,3,5); channel 36 then 40; undocumented opcode `0x7F`.

**Start vs solution.** Start prints `?` for every kind and `-` for every param,
failing the command/event counts and the differential criteria. Solution
passes.
