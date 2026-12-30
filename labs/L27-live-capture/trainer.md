# L27 trainer notes

**Timing.** 30 minutes: 10 on the usbmon format and scope discipline, 15 to
complete the decoder, 5 to discuss the three taps (usbmon/ftrace/drgn, D62).

**Hardware note.** This is the HW lab of Part VII, but the check runs on the
shipped synthetic `sample-usbmon.txt`, so it passes without a device. If a
learner has their own USB adapter, they can save a real decoded capture as
`$OUT/usbmon.txt` and `run.sh` uses it instead. Enforce scope: capture only
their own device, filtered by bus and address.

**What the lab teaches.** The same message header appears on the bus as in the
driver; usbmon gives the ground-truth bytes. Direction comes from the endpoint,
kind from the sequence bit.

**Usual failures.**
- Splitting the endpoint token wrong: it is like `Bo:2:007:2`; match the `Bo`/
  `Bi` prefix.
- Forgetting to strip spaces before `bytes.fromhex` (usbmon groups bytes in
  words).
- Reinterpreting words as little-endian integers: the `= hex` is a byte stream,
  not words; read it byte for byte, then parse `seq` as little-endian.

**Answers.** `solution/decode.py`. Expected: 2 commands, 2 events; notification
`0x12` with seq `0x8000`.

**Start vs solution.** Start prints `?` direction and zero fields, failing all
criteria. Solution passes.
