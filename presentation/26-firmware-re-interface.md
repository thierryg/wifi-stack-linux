---
module: 26
title: "Firmware reverse engineering: the interface"
part: VII
minutes: 180
slides: 30
labs: L26, L27
kernel: 7.3
---

## How is the host/firmware protocol recovered, from the outside in?

After this module you can:

- state the legal basis for analyzing firmware on hardware you own
- recover a command and event protocol from in-tree headers first, then from live capture
- isolate a field by varying one input and diffing the frames
- write a scapy or Wireshark dissector and parse a container with binwalk

::: security
**Legal and ethical frame (26.1).** You analyze firmware for hardware you **own**, to achieve interoperability, maintenance, and security. You **never redistribute** firmware; labs capture only your own traffic and read only your own `/lib/firmware` or a synthetic fixture. Findings go through **coordinated disclosure**. Basis: EU Directive 2009/24/EC Art. 6 (decompilation for interoperability, confined to the parts needed, not shared for other purposes); US 17 U.S.C. 1201(f)/(j) and the triennial security-research exemption (37 C.F.R. 201.40, re-checked each cycle). Verification items V25 and V26.
:::

::: notes
Open on the legal frame; it is item 26.1 of the outline, not an afterthought. Directive 2009/24/EC Article 6 permits decompilation to achieve interoperability when the information is not otherwise available, confined to the parts necessary, and not used for other goals or handed to others except as needed for interoperability. Article 8 voids any contract term that tries to forbid this. In the US, 1201(f) covers reverse engineering for interoperability and 1201(j) security testing, supplemented by a triennial good-faith security-research exemption that must be re-read each cycle because it is renewed, not permanent.

The ethical frame is simpler and stricter than the law: own the hardware, capture only your own traffic, never redistribute firmware, report through coordinated disclosure. The labs enforce it by generating synthetic protocols and blobs. This module recovers an *interface*; Module 27 goes inside the image.
:::

## Outside-in: four ways to the same protocol

1. **Open sources first**: in-tree driver headers and enums (lawful, accurate, free)
2. **Live capture**: usbmon, ftrace, drgn on the rings
3. **Differential analysis**: vary one input, diff the frames
4. **Dissector and carving**: encode what you learned; parse the container

::: notes
Set the shape of the module. Reverse engineering a protocol is not one technique but a pipeline that moves from the cheapest, most lawful evidence to the most involved. You always start from open sources, because for in-tree devices the driver headers *are* the protocol specification, and reading them is unambiguously legal and far more accurate than guessing.

Only when the headers run out, when the firmware supports an undocumented command, or when you need to see real values, do you capture live traffic. Then differential analysis turns raw bytes into labeled fields. Finally you encode the result as a dissector so the next capture is readable, and you carve the firmware container to connect the protocol to the handlers inside.

Each stage has a lab or a worked example here. Keep the four-step shape in mind; it generalizes to any device, not just Wi-Fi.
:::

## Start from the in-tree driver

- If the chip has an upstream driver, its headers describe the protocol you want
- Find it: `drivers/net/wireless/<vendor>/...`, then the `fw/api/` or `wmi.h`/`mcu.h` files
- These are **open source**, authoritative, and version-matched to a kernel
- Reverse only what the headers do **not** cover

::: notes
The first question for any device is "is there an in-tree driver?" For almost every Wi-Fi chip that ships on Linux there is, and that changes everything. The driver headers define the command enums, the structure layouts, the event types, and the boot handshake. Reading them is not reverse engineering at all; it is reading documentation that happens to be written in C.

So the discipline is: exhaust the open sources before you touch a capture. Locate the driver under `drivers/net/wireless`, open its `fw/api/` directory (iwlwifi), its `wmi.h` (ath), or its `mcu.h` (mt76), and build your protocol model from the enums and structs. You will often find that ninety percent of what you needed was already there.

What remains, the undocumented opcodes, the vendor commands, the fields the header marks reserved, is the real reverse-engineering target. The next slides capture those.
:::

## The enums are the opcode map

```c
/* drivers/net/wireless/ath/ath10k/wmi.h, Linux 7.3 */
enum wmi_event_id {
    WMI_SERVICE_READY_EVENTID = 0x1,
    WMI_READY_EVENTID,            /* firmware is up */
    /* ... scores of command and event ids ... */
};
struct wmi_cmd_hdr {
    __le32 cmd_id;                /* opcode in low 24 bits */
};
```

::: notes
Here is what "the enum is the opcode map" means in practice. ath10k's `wmi.h` enumerates every command and event the firmware understands, with their numeric ids, and `struct wmi_cmd_hdr` shows exactly where the opcode sits in a message: the low 24 bits of `cmd_id`, with the top byte reserved for a platform-privilege field (`WMI_CMD_HDR_CMD_ID_MASK 0x00FFFFFF`).

For iwlwifi the equivalent lives across `fw/api/commands.h` and the per-subsystem headers, keyed by the opcode and group id from last module's `iwl_cmd_header`. For mt76 it is the `cid`/`ext_cid` constants near `mt76_connac2_mcu_txd`.

When you later watch live traffic, you are matching observed opcodes against these enums. A value that appears on the wire but not in the enum is either a newer firmware's command or a vendor-reserved one, and it is the thing worth investigating. The lab L26 protocol deliberately includes one such "undocumented" opcode to recover.
:::

## Structure layouts and bitfields

- Each opcode has a payload `struct`; read its fields, types, and `__le`/`__be` tags for endianness
- Bitfields and `__packed` tell you the exact wire layout
- Macros like `WMI_CMD_HDR_CMD_ID_MASK` reveal packed sub-fields
- Note which fields the header marks `reserved`: those are reverse-engineering candidates

::: notes
A protocol model is opcodes plus payload layouts. The driver gives you both. For each command and event you care about, find its payload structure and read it as a wire format: `__le32` means little-endian 32-bit on the wire, `__packed` means no padding, a bitfield plus a mask macro means several values share a word.

Endianness is not cosmetic. Get it wrong and every multi-byte field reads as garbage, which beginners often misdiagnose as "wrong opcode." The `__le`/`__be` tags settle it; most Wi-Fi firmware is little-endian, but confirm per field.

The `reserved` fields are where documentation ends and reverse engineering begins. A field the header ignores may carry something in a newer firmware, or may be a vendor extension. Differential analysis, later in this module, is how you find out what a reserved field does without any documentation at all.
:::

## Version your findings against the kernel

- Firmware ABIs change; a header is only true for a kernel version and a firmware API level
- Record the kernel tag and the firmware version string with every finding
- iwlwifi images carry a 64-byte human-readable version; ath10k an `ATH10K_FW_IE_FW_VERSION` IE
- A command's payload can change: `IWL_UCODE_TLV_CMD_VERSIONS` declares per-opcode versions

::: notes
Firmware is a moving target, and a reverse-engineering note without a version is worthless. The same opcode can carry a different payload across firmware releases; iwlwifi makes this explicit with `IWL_UCODE_TLV_CMD_VERSIONS`, a table in the image declaring which version of each command the firmware expects, and a wide command header that carries a version byte.

So treat every finding as a triple: kernel version of the header you read, firmware version string of the image you captured against, and the opcode version if the family has one. The firmware version is easy to get: `strings` the image for the human-readable string (iwlwifi) or decode the version IE (ath10k).

This discipline is the same one Module 8 applied to kernel code, now extended across the boundary. In Lab L26 the synthetic protocol carries a version field so learners record it with their dissector.
:::

## The recovery workflow, end to end

![D61. Protocol recovery workflow, from headers to a validated dissector](../diagrams/D61-protocol-recovery-workflow.mmd)

::: notes
This activity diagram is the module on one slide. Start at the headers: build a model of opcodes and payloads. If that answers your question, stop; you have interoperability information lawfully and cheaply.

If not, capture live traffic at the right vantage point for the bus. Correlate each captured message with the action that caused it. Where a field is unexplained, run differential analysis: change one input, diff the frames, and label what moved. Feed every labeled field back into the model, and encode the model as a dissector so the next capture is readable without re-deriving anything.

The loop matters. Reverse engineering is iterative: the dissector exposes the next unknown field, which sends you back to another differential experiment. You are done when the dissector labels every field of every message you care about and nothing is left as "unknown bytes." Keep this diagram visible through the capture slides.
:::

## Three vantage points for live capture

![D62. Capture path: usbmon, ftrace, and drgn on the rings](../diagrams/D62-capture-path.mmd)

::: notes
Where you tap depends on the bus and on what you want to see. The diagram shows three taps on the same path. **usbmon** sits at the USB bus and records every URB to and from the device: for a USB dongle it shows the exact bytes crossing the boundary, which is the ground truth. **ftrace and driver tracepoints** sit in the driver and show commands as the driver framed them, with symbolic context the raw bus lacks. **drgn** reads live kernel memory, so it can walk the DMA rings of a PCIe device where there is no bus sniffer to attach.

Use them together. The bus tap gives you bytes but no names; the tracepoint gives you names but may hide reformatting; drgn gives you the in-memory rings and descriptors directly. Cross-checking the three resolves ambiguity: if the tracepoint and the bus bytes disagree, the driver reformatted the message, and that is itself a finding.

Lab L27 is the hardware lab here, with a synthetic capture fallback so it runs without a device.
:::

## usbmon captures the URB stream

- `modprobe usbmon`; read `/sys/kernel/debug/usb/usbmon/<bus>u` or capture in Wireshark
- Each line is a URB: timestamp, direction, endpoint, length, data bytes
- Bulk OUT endpoints carry commands; bulk IN carry events and frames
- Capture **only your own device's** traffic; filter by bus and device number

::: notes
For a USB Wi-Fi adapter, usbmon is the cleanest tap: it is in-kernel, needs no extra hardware, and records the literal bytes. Load the `usbmon` module and either read the debugfs text interface or capture the `usbmonN` interface in Wireshark, which already has a USB dissector to frame the URBs.

Each URB line tells you direction (submission or callback, IN or OUT), the endpoint, the length, and the payload. On a Wi-Fi dongle the control messages flow on bulk endpoints; you will see command-sized writes OUT and event- or frame-sized reads IN. Match them to the opcodes from the headers.

Scope discipline is concrete here: filter to your own device's bus and address so you never record an unrelated device's traffic. That is both good hygiene and the legal boundary of "your own hardware." The lab ships a small synthetic usbmon-style capture so the decoding step runs without a dongle.
:::

## Reading a usbmon line

```
# usbmon text, one submission then its callback (synthetic example)
ffff... 3216 S Bo:2:007:2 -115 16 = 01040000 2a000000 11223344 55667788
ffff... 3999 C Bi:2:007:1 0    12 = 81040000 00000000 cafe0000
```

- `S`/`C` submit or complete; `Bo`/`Bi` bulk OUT/IN; `2:007:2` bus:device:endpoint
- `16`/`12` byte counts; `=` then the hex payload
- First word `01040000`: opcode `0x01`, group `0x04`; reply sets bit 15 → `81040000`

::: notes
Walk the two lines. The first is a submission, bulk OUT, 16 bytes: a command. Read the payload as the header you recovered last module: little-endian, so `01040000` is opcode `0x01` in group `0x04`, sequence `0x0000`. The rest is the payload.

The second is a completion, bulk IN, 12 bytes: the response. Its first word `81040000` is the same opcode and group with bit 15 of the sequence word set, the firmware's "this is from me" marker. The `cafe` in the payload is a status, echoing the alive constant from Module 25 as a nod.

This is the whole skill in miniature: take a raw URB, apply the header layout, and read identity and direction. Everything else is payload, which differential analysis decodes. The example is synthetic and labeled as such; the real values live in the lab capture.
:::

## ftrace and driver tracepoints

- Wireless drivers define tracepoints; enable them under `/sys/kernel/tracing/events/`
- iwlwifi: `iwlwifi_dev_hcmd` and related trace the host commands as framed
- `trace-cmd record -e 'iwlwifi*'` then `trace-cmd report`
- Tracepoints show the driver's view: symbolic, but after any reformatting

::: notes
Where the bus tap shows bytes, tracepoints show meaning. The wireless drivers instrument their command paths. iwlwifi's `iwlwifi_dev_hcmd` tracepoint fires on each host command with its opcode and payload; cfg80211 and mac80211 tracepoints (Module 21) sit above, showing the request that triggered it. Enable them in the tracefs `events` tree or with `trace-cmd record -e`.

The value is correlation. A single `iw` command produces a cascade: an nl80211 request, a mac80211 action, a driver host command, and a bus transfer. Tracepoints let you line those up and see which high-level action produced which opcode, which is exactly the "correlate each message with its cause" step of the workflow.

The caveat: a tracepoint shows the message as the driver built it, which may differ from the bytes on the wire if the bus layer reframes. That is why you cross-check with usbmon or drgn. Disagreement is information.
:::

## drgn walks the DMA rings

```python
# drgn, inspect an iwlwifi command queue (illustrative; fields are driver-private)
from drgn import prog
trans = prog["..."]            # locate the transport for the phy
txq = trans.txq[0]             # the command queue
print(hex(txq.read_ptr), hex(txq.write_ptr))
# dump the descriptors between read and write to see pending commands
```

- drgn reads live kernel memory with types from DWARF; no bus sniffer needed
- Reaches PCIe devices where there is no USB bus to tap
- Lab L05 introduced drgn; here it targets the command ring

::: notes
PCIe devices have no equivalent of usbmon, because the "bus" is DMA into host memory. drgn fills the gap: it attaches to the running kernel, reads structures with their real types from debug info, and so can walk the driver's transmit and command queues directly in memory.

The sketch finds the command queue and its read and write pointers; the descriptors between them are commands the host has queued but the device has not yet consumed. Dereferencing a descriptor's buffer pointer shows the command bytes, which you read with the header layout. Because drgn uses DWARF types, you get field names, not offsets, when the structure is in the driver's debug info.

The fields here are driver-private and change between versions, so this is a method, not a script to copy. Lab L05 taught the drgn basics on cfg80211 objects; the reverse engineer applies the same tool one layer down, on the ring that feeds the firmware.
:::

## Differential field analysis

![D63. Differential field analysis: vary one input, diff the frames, label the field](../diagrams/D63-differential-field-analysis.mmd)

::: notes
When the headers run out, this is how a reserved or unknown field gets a name without any documentation. The principle is the controlled experiment: hold everything constant, change exactly one input, and see which bytes of the message move.

Set a channel to 36, capture the config command, then set it to 40 and capture again. Diff the two commands: the bytes that changed encode the channel. Change the transmit power and only the power field moves. Change nothing and capture twice to find the fields that vary on their own, such as sequence numbers and timestamps, so you can discount them.

The diagram shows the loop: choose a variable, capture a baseline, change the variable, capture again, diff, and attribute the delta to the variable. Repeat per field. It is slow and certain, the opposite of guessing. Over an afternoon it turns an opaque command into a labeled structure. The next slides make the method precise.
:::

## One variable at a time

- Capture a **baseline**, change exactly **one** input, capture again, diff
- Bytes that moved belong to that input; bytes that always move are counters or time
- Repeat per input until every field is attributed
- Beware coupled fields: a length that changes when you change the payload

::: notes
Discipline is everything. The method only works if you change one thing. If you change the channel and the bandwidth together, you cannot tell which field is which, and you will mislabel both. Script the captures so the only difference between two runs is the one input under test.

Separate the self-varying fields first. Capture the same command twice with no change; whatever differs is a sequence number, a timestamp, or a nonce, and you set it aside. Now the fields that move only when you move an input are the ones you can attribute.

Coupled fields are the subtle trap. A length field moves when you change the payload it measures, which can look like the payload encodes the length. Recognize the relationship: if a field always equals the size of what follows, it is a length, and that is itself a finding you will need when auditing the parser in Module 27.
:::

## From diffs to a field map

- Collect the per-input deltas into a byte-offset map of the message
- Classify each field: constant, counter, enum, length, address, payload
- Confirm types with endianness and plausible ranges
- The map is the input to the dissector and to the handler audit

::: notes
Each differential experiment gives you one fact: "bytes 8-11 encode the channel." Accumulate them into a map of the whole message, offset by offset, until nothing is unattributed. Then classify: a field that never changes is a constant or a reserved zero; one that increments is a counter; one that takes a few discrete values is an enum; one that equals the following size is a length; one that looks like a pointer into firmware memory is an address; the rest is payload.

The classification is not academic. A length field reachable from the air is the first thing Module 27 audits, because a firmware handler that trusts it without bounds checking is the classic parser bug. An address field hints at where in the image the handler reads or writes.

The finished map is the bridge between this module and the next: it tells the static analysis which handler to look at and what inputs reach it. It is also the specification your dissector encodes.
:::

## I17. The command and event field map

![I17. A recovered command/event field map with offsets, types, and direction](../illustrations/I17-command-event-field-map.svg)

::: notes
This illustration is what the end of differential analysis looks like: a byte-offset map of a command and its matching event, every field named and typed. Across the top, the command: header (opcode, group, sequence), then the attributed payload fields, a length, and the data it measures. Below, the event with bit 15 set in its sequence, a status, and its own payload.

Point out the correspondence between the two. A well-designed protocol pairs a command with an event that echoes the sequence and reports a status; recognizing the pairing is how you match request to response in a busy capture. The length field is highlighted because it is the security-relevant one: the field a parser must validate.

This map is the deliverable of the module's analysis half and the input to its synthesis half, the dissector. In Lab L26 the learner produces exactly such a map for the synthetic protocol, and the check verifies the offsets.
:::

## Endianness, lengths, and sequence numbers

- Confirm endianness on a field of known value (a channel number, a known constant)
- A length may count bytes, words, or elements, and may or may not include the header
- Sequence numbers pair responses to commands; the unsolicited bit marks events
- Timestamps and nonces vary on their own: identify and exclude them early

::: notes
Three field types cause most of the errors, so pin them down deliberately. Endianness: find a field whose value you know, such as the channel you set, and check whether it reads correctly little- or big-endian; apply that to the whole message. Most Wi-Fi firmware is little-endian but confirm rather than assume.

Length semantics vary more than people expect. A length can count bytes or 32-bit words; it can include or exclude the header; it can measure a sub-element rather than the whole payload. Decide which by changing the measured data and watching the field. Getting this exactly right matters for the audit: the parser's safety depends on how the length is interpreted.

Sequence numbers and nonces you already separated with the no-change capture. Keep a note of which offsets they occupy so your dissector displays them without treating their changes as meaningful.
:::

## A scapy dissector layer

```python
# scapy layer for the recovered command (illustrative)
from scapy.fields import ByteField, LEShortField, LEIntField
from scapy.packet import Packet
class FwCmd(Packet):
    name = "FwCmd"
    fields_desc = [ByteField("opcode", 0), ByteField("group", 0),
                   LEShortField("seq", 0), LEShortField("length", 0),
                   LEIntField("param", 0)]
```

- Encode the field map as a `Packet` subclass; scapy then parses and builds
- Dissect a capture: `FwCmd(raw_bytes)` shows named fields
- Scriptable: feed it a usbmon capture and label every frame

::: notes
A dissector is the field map made executable. scapy makes it a few lines: declare the fields in order with their types, little-endian where the map said so, and scapy gives you both parsing (bytes to named fields) and building (named fields to bytes). The building direction is useful for generating test inputs in a controlled lab.

Run it over a capture and every message becomes a labeled record instead of hex. Chain it with the direction and opcode logic so an event with bit 15 set is shown as a response. Now a capture you could not read is self-documenting, and the next unknown field stands out because it is the one scapy still shows as raw.

This is Lab L26's deliverable: a scapy layer for the synthetic protocol that labels command and event frames, checked against known offsets. The lab uses a generated capture, so no real device traffic is involved.
:::

## A Wireshark Lua dissector

```lua
-- Wireshark Lua dissector for the recovered protocol (illustrative)
local p = Proto("fwcmd", "Firmware command")
local f_op  = ProtoField.uint8 ("fwcmd.op",  "opcode")
local f_seq = ProtoField.uint16("fwcmd.seq", "sequence", base.HEX)
p.fields = { f_op, f_seq }
function p.dissector(buf, pinfo, tree)
    local t = tree:add(p, buf())
    t:add(f_op, buf(0,1)); t:add_le(f_seq, buf(2,2))
end
```

- Register the proto on the USB endpoint so captures decode automatically
- Lua dissectors are reloadable and shareable within your team
- Same field map as scapy, in Wireshark's UI

::: notes
Wireshark Lua gives the same field map a place in the GUI, which is better for interactive exploration of a large capture. Declare a `Proto`, its `ProtoField`s, and a `dissector` function that adds fields from byte ranges; `add_le` handles little-endian. Register it against the USB bulk endpoint your device uses and Wireshark decodes every matching frame as you scroll.

The advantage over a script is navigation: filter on `fwcmd.op == 1`, follow a command to its response by sequence, and see the field map applied to thousands of frames at once. The advantage of scapy is automation and crafting inputs. Teams usually keep both, generated from the same field map.

A dissector is lawful interoperability work in the clearest sense: it documents a protocol so an independently written tool can speak it. It is also shareable in a way firmware never is, which is the right side of the redistribution line.
:::

## Validate the dissector

- Re-run it on the captures you learned from: every field must parse and round-trip
- Cross-check against the driver headers where they overlap
- Confirm length fields by building a message and comparing to a real one
- An unparsed tail means an unknown field remains: back to differential analysis

::: notes
A dissector is a hypothesis about the protocol, and it must be tested. First, re-run it on the captures you derived it from and confirm every field parses with sensible values and that build-then-parse round-trips. Second, cross-check against the headers: where the driver documents a field, your dissector must agree, and a disagreement means you mislabeled something or the firmware differs from the header.

Length fields deserve a specific test because they matter for the audit: build a message with a known payload size and check the length field matches a captured one. Getting length semantics exactly right is the difference between a dissector that merely displays and one you can trust to reason about parser safety.

If the dissector leaves an unparsed tail or a field whose values make no sense, you are not done: an unknown field remains, and you loop back to differential analysis. The lab's check enforces this by requiring every field of the sample frames to be labeled.
:::

## binwalk opens the container

- `binwalk firmware.bin` scans for known signatures, strings, and entropy
- It locates embedded sections: compressed blobs, certificates, filesystems
- Use it to find where code ends and data or signatures begin
- Then carve with `dd` or binwalk's extraction for a closer look

::: notes
Module 25 showed that a firmware file is a container. binwalk is the general tool for finding structure in an unknown binary: it scans for magic numbers, string tables, and entropy changes, and reports offsets. On a firmware image it flags the human-readable version string, any compressed or high-entropy regions (likely signatures or packed code), and sometimes embedded certificates or small filesystems.

The entropy plot is the most useful view. Code has moderate entropy; compressed or encrypted data has high, flat entropy; padding is near zero. The boundaries between these regions are where one section ends and the next begins, which tells you where to carve.

binwalk is a starting map, not an authority: it guesses from signatures and can be wrong on a custom container. For an in-tree device you already have the real layout from the headers, and you use binwalk to confirm and to find the undocumented regions. The image has binwalk only if added; Lab L26 uses a pure-Python TLV reader instead.
:::

## A custom TLV reader

```python
# a minimal, defensive TLV walker (the Module 25 iwlwifi shape)
def walk_tlv(buf, off):
    out = []
    while off + 8 <= len(buf):
        t, n = int.from_bytes(buf[off:off+4], "little"), \
               int.from_bytes(buf[off+4:off+8], "little")
        if off + 8 + n > len(buf):      # refuse to read past the end
            raise ValueError("truncated TLV")
        out.append((t, off + 8, n))
        off += 8 + ((n + 3) & ~3)        # 4-byte alignment
    return out
```

::: notes
binwalk finds structure heuristically; a custom reader parses the structure exactly. When you know the container is TLV, a dozen lines read it precisely: for each record, read the little-endian type and length, record the payload offset, and advance by the length rounded up to the four-byte alignment Module 25's `ALIGN(tlv_len, 4)` requires.

Note the one defensive line: before trusting the length, check that the record actually fits in the buffer, and refuse if not. That single check is the lesson of the whole security half of Part VII. A parser that advances by an attacker-influenced length without bounds-checking is the bug class Module 27 audits; writing your *own* parser defensively is how you internalize what the firmware's parser should do.

This exact shape is Lab L24's starting point, completed by the learner, and reused by Lab L26 to carve the protocol's container. It reads only synthetic blobs the lab generates.
:::

## Entropy, compression, and where parsing stops

- High flat entropy marks compressed or signed regions: you can locate but not decode them
- The signature is a hard boundary: read up to it, never forge past it
- Compression may need the firmware's own codec; often you can skip it for an audit
- Record offsets and sizes; the map feeds Module 27's memory layout

::: notes
Not every region yields to a reader. Compressed sections need the firmware's codec, which may be a standard one binwalk recognizes or a custom one you would have to reverse separately. For an audit you often do not need to: the handler you care about is usually in the plainly decodable code region, and the compressed region may be data or a second image.

The signature region is where parsing deliberately stops. You can find it by its high, flat entropy and by the `SECURE_SEC_*` or equivalent records, and you can confirm its size, but you neither decode nor forge it. That boundary is the legal and ethical line restated as a technical fact: analysis reads; it does not produce a signed image.

What you keep is a map of offsets and sizes, which regions are code, data, calibration, signature. That map is the starting memory layout for Module 27, where the code regions get loaded into a disassembler.
:::

## From the interface to the image

- Each opcode is handled by a function inside the firmware image
- The protocol you recovered names the inputs that reach that function
- A length or buffer field from the field map is the input to trace in Module 27
- The dispatch table (Module 27) maps opcode to handler address

::: notes
The two halves of Part VII meet here. You have recovered the protocol: opcodes, payloads, which fields are lengths and which are buffers. Every one of those opcodes is dispatched inside the firmware to a handler function. The protocol is the list of doors; the image is the rooms behind them.

The bridge is the dispatch table. Firmware almost always routes a command by looking its opcode up in a table of handler addresses, and Module 27 recovers that table. Once you have it, the opcode you found interesting on the wire points directly to the code that processes it, and the field map tells you which inputs that code receives from the air.

So the interface work is not an end in itself; it aims the static and dynamic analysis. You do not disassemble a whole firmware image blindly. You follow a specific over-the-air input to a specific handler, which is tractable and which keeps the audit focused on reachable, security-relevant code.
:::

## Which handler does a command reach?

- Watch a command on the ring, then find its opcode in the dispatch table (Module 27)
- Over-the-air inputs (beacons, probe responses) reach receive-side parsers first
- Prioritize **pre-authentication**, **remotely reachable** handlers for audit
- Everything stays on hardware you own; no third-party network is touched

::: notes
Prioritization is what separates a focused audit from an endless one. A firmware has hundreds of handlers; you cannot read them all, and most are not interesting. The ones that matter are reachable by an attacker before authentication and over the air: the code that parses a beacon, a probe response, an association response, or any information element, because any device in range can send those.

The method chains the whole part. The field map (this module) tells you which inputs are attacker-controlled. The dispatch table (Module 27) tells you which function handles them. You read that function for the bug classes Module 27 lists, and if you find one, you report it through coordinated disclosure.

Say the scope boundary once more because it is easy to drift: every step is on your own hardware, with your own captured traffic and your own firmware image. You are auditing a parser you could be attacked through, not attacking anyone.
:::

## Keep it legal: your own traffic, your own firmware

- Capture only traffic to and from **your** device; filter by bus and address
- Read only firmware you are licensed to run on hardware you own
- Never redistribute a firmware image, even a fragment, even privately
- Document scope and consent; for a product, get written authorization

::: notes
Make the operational rules explicit, because the legal theory from slide one only protects conforming practice. Capture scope: filter usbmon or your sniffer to your own device so you never incidentally record another device's data. Firmware scope: analyze only images you are licensed to run on hardware you own, which is the normal case for `/lib/firmware` on your own machine.

Redistribution is the bright line. The interoperability exemptions let you *analyze* firmware; none of them let you *share* it. A dissector, a field map, and a bug report you may share freely, because they are your own work describing a protocol. The firmware bytes you may not, not as a file, not as a large excerpt, not "just for a colleague."

For professional work, add written authorization and a defined scope, exactly as for any penetration test. The labs model this: they generate synthetic data so the scope question never even arises.
:::

## Coordinated disclosure starts here

- A field or handler finding that is a security bug goes to the vendor, not a talk
- Give a clear report: version, trigger, impact, and a minimal reproducer
- Agree a timeline; let the signed fix ship before public detail
- Module 27 walks the full disclosure timeline

::: notes
If the interface work turns up something that looks like a vulnerability, a length a handler might trust, an opcode that does something dangerous, the right next step is coordinated disclosure, and it starts the moment you suspect it, not after you have a polished exploit. In fact you should not build a working exploit at all for this course; a minimal reproducer that demonstrates the bug class is enough and is safer to handle.

A good report gives the vendor what they need to confirm and fix: the firmware version, the exact trigger, the observed impact, and a reproducer. You agree a disclosure timeline, typically on the order of ninety days, and you let the vendor ship a signed fix before public technical detail, because users cannot patch firmware themselves.

Module 27 details the full timeline and the backport. The point here is that the interface phase already produces reportable findings, and the disclosure discipline applies from the first suspicion.
:::

## Source walk: headers and tools

| Read or run | Question to answer |
|---|---|
| `ath/ath10k/wmi.h` | What is the opcode map and header? |
| `intel/iwlwifi/fw/api/*.h` | How are commands and events declared? |
| `mediatek/mt76/mt76_connac_mcu.h` | Where is the MCU opcode and length? |
| `modprobe usbmon`; Wireshark USB | What bytes cross the boundary? |
| `/sys/kernel/tracing/events/iwlwifi/` | How does the driver frame a command? |
| drgn on the command queue | What is pending in the ring? |

::: notes
Give pairs a row for twenty minutes. The split between the top three (open sources) and the bottom three (live capture) is the module's whole argument: read first, capture second.

For the capture rows, the learners can do them for real on the lab VM against mac80211_hwsim-adjacent paths, or on their own machine against their own adapter, within scope. The point is to feel how a single high-level action fans out into driver commands and bus transfers, and how the three taps give complementary views.

Lab L26 and L27 follow. L26 is the pure-software core: recover a synthetic protocol and write a dissector that labels its frames, with the check verifying the field offsets. L27 is the hardware lab: capture a live firmware interface with usbmon or ftrace, decode it with your dissector, and fall back to a shipped synthetic capture so it passes without a device.
:::

## Common mistakes

- Reversing from scratch when the in-tree headers already document the protocol
- Changing two inputs at once and mislabeling both fields
- Getting endianness or length semantics wrong, then blaming the opcode
- Trusting a tracepoint as the wire format when the bus layer reframed it
- Capturing traffic beyond your own device
- Redistributing a firmware fragment to "help" a report

::: notes
Ask for war stories. The first mistake is the most wasteful: people love to sniff before they read, and spend a day deriving what `wmi.h` states outright. Read the headers first, every time.

The differential mistakes, two variables at once, wrong endianness, wrong length semantics, are the ones that produce confident, wrong field maps. The discipline of one change per capture and a known-value endianness check prevents them.

The last two are the ethics mistakes, and they are the ones with consequences outside the lab. Capturing beyond your own device, or sharing firmware bytes to make a report easier, steps outside the exemptions this whole part relies on. The labs are built so these cannot happen: synthetic protocols, synthetic captures, synthetic blobs. Carry that discipline to real hardware.

Labs L26 (45 min) and L27 (30 min) follow this slide.
:::

## Summary and review questions

Recover the protocol from open sources first, then live capture; isolate fields by diffing; encode the result as a dissector; carve the container to reach the handlers.

1. What is the lawful first source for an in-tree device's protocol, and why?
2. Why capture the same command twice with no change?
3. Which three taps suit USB, PCIe, and "the driver's view," and what does each show?
4. How do you confirm endianness without documentation?
5. What makes a length field the security-relevant one for the next module?
6. State the redistribution rule for firmware and for your dissector.

::: notes
**Answers**

1. The in-tree driver headers: they are open source, authoritative, version-matched, and reading them is unambiguous interoperability work, cheaper and more accurate than capture.
2. To identify fields that vary on their own, sequence numbers, timestamps, nonces, so they can be excluded before attributing fields to inputs.
3. usbmon for USB (literal bus bytes); drgn for PCIe (the in-memory DMA rings); ftrace/tracepoints for the driver's framed view (symbolic, post-reformatting).
4. Read a field of known value, such as a channel you set, both ways and keep the interpretation that matches; apply it consistently.
5. A firmware handler that advances or copies by an attacker-influenced length without bounds-checking is the classic parser bug; the length field is the input that drives it.
6. Never redistribute firmware, not even a fragment. Your dissector, field map, and bug report are your own work and may be shared.
:::
