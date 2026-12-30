---
module: 27
title: "Firmware reverse engineering: static and dynamic"
part: VII
minutes: 180
slides: 30
labs: L28, L29
kernel: 7.3
---

## How is a firmware handler understood and audited safely?

After this module you can:

- identify a firmware's architecture, endianness, load address, and reset vector
- load an image into Ghidra, with a SLEIGH module for an exotic core
- recover the command dispatch table and emulate one handler under Unicorn
- audit an over-the-air parser for a bug class and report it through coordinated disclosure

::: security
**Legal frame, restated and binding.** Static and dynamic analysis here is on firmware for hardware you **own**, for interoperability, maintenance, and security, and firmware is **never redistributed**. This module teaches you to **find and report** flaws, never to weaponize them: no working exploit, no signature bypass, no steps to run modified firmware on a device. An audit **locates a bug class and its fix**. Basis: EU Directive 2009/24/EC Art. 6; US 17 U.S.C. 1201(f)/(j) and the triennial security-research exemption (37 C.F.R. 201.40). Items V25, V26.
:::

::: notes
The capstone of Part VII. Module 26 recovered the interface from outside; this module goes inside the image, statically with a disassembler and dynamically with an emulator, to understand and audit a specific handler the interface pointed at.

Read the security callout and mean it. Everything here stops at *find and report*. We recover a dispatch table and emulate a handler to understand it; we audit a parser to locate a bug class and propose its fix; we never produce a working exploit, never bypass a signature, never run modified firmware on a device. Those lines are legal, safety, and regulatory at once, and the labs are built so they cannot be crossed: the audit target is a deliberately vulnerable parser the lab provides, and the "firmware" is a synthetic blob.

The reward for the discipline is real: the ability to audit the code that runs on a beacon before any handshake, which is the most exposed code in the whole stack.
:::

## Static first, then dynamic

1. **Identify**: architecture, endianness, load address, reset vector
2. **Load**: image into Ghidra; carve the code region; map memory
3. **Recover**: the dispatch table; name handlers from the protocol
4. **Emulate**: one handler under Unicorn with a minimal harness
5. **Audit**: the parser for a bug class; propose the fix; disclose

::: notes
Lay out the pipeline so the class holds the whole shape before the details. Static analysis, reading the image without running it, comes first because it is safe and gives structure: what architecture, what memory layout, which function handles which opcode. Dynamic analysis, running a handler under emulation, comes second because it answers questions static reading cannot: what does this code actually do with this input.

The two reinforce each other. Static analysis tells you which handler to emulate and what its inputs are; emulation confirms your reading and exposes behavior that is hard to see statically, such as a bounds check that is missing on one path. The audit sits on top of both.

Each stage is a slide group and a lab. L28 covers identify, load, and recover; L29 covers emulate and audit. Keep this five-step list as the spine; every later slide is one step in more detail.
:::

## Identify the architecture and endianness

![D64. Architecture identification: from unknown bytes to a named core](../diagrams/D64-architecture-identification.mmd)

::: notes
The first and most consequential decision. Module 25 gave the method; here it becomes the first lab step. You have a code region carved from the container (Module 26). Is it ARC, Xtensa, Cortex-M, something else, and is it little- or big-endian?

The diagram shows the funnel. If the blob is ELF, `e_machine` names the architecture outright, but most firmware is raw. So you fall back to decode fit: try a candidate architecture, disassemble, and judge the result. Correct architecture produces recognizable function prologues, sane control flow, and a reset vector that points into code; the wrong one produces branches into data and nonsense stacks.

Byte histograms and instruction-frequency hints help narrow candidates before you try them. Public tooling and write-ups document the signatures of the common Wi-Fi cores. The output of this stage is a committed decision: this is architecture X, endianness Y, which everything downstream depends on. Lab L28 makes the learner reach that decision from a synthetic blob.
:::

## Reading the header and reset vector

- Many bare-metal images start with a small header or a vector table
- The **reset vector** is the first instruction the core runs after reset
- On Cortex-M the vector table begins with the initial stack pointer then the reset handler address
- A plausible reset vector that points into the code region confirms both architecture and load address

::: notes
A firmware image is not shapeless. Bare-metal code usually begins with a vector table or a small header, and the single most useful entry is the reset vector: the address the core jumps to after reset. Find it and you have the entry point, which anchors the whole disassembly.

Cortex-M is the friendliest example and worth showing because its format is public: the image begins with the initial stack pointer value, then the address of the reset handler, then the exception vectors. If the second word is a plausible code address with the Thumb bit set, you are almost certainly looking at a Cortex-M image, and that word is your entry point. ARC and Xtensa have their own conventions, documented in their ISA manuals.

The reset vector does double duty: it confirms the architecture (the format only makes sense for the right core) and it reveals the load address, because the vector holds an absolute address that tells you where the image expects to live. The next slide uses that.
:::

## Finding the load address from cross-references

- The **load address** is where the image expects to sit in memory
- Absolute addresses in the vector table and in pointer tables reveal it
- Choose the base that makes internal pointers land inside the image
- Confirm against SRAM addresses the driver already knows (Module 25 alive pointers)

::: notes
A raw image has no inherent address; the disassembler needs to know where it loads so that absolute references resolve. Guess wrong and every pointer points to nowhere. The trick is self-consistency: the image is full of absolute addresses, in the vector table, in jump tables, in pointer constants, and the correct base is the one that makes those addresses land inside the image.

Practically, you take a cluster of word-sized values that look like pointers, assume they target code or data in the image, and solve for the base that puts them in range. Ghidra's analysis can help once you give it a candidate. When internal references suddenly resolve to real functions and strings, the base is right.

Module 25 gives you a cross-check for free. The alive notification handed the driver SRAM addresses, `error_event_table_ptr`, `log_event_table_ptr`, and those are inside the firmware's memory. If your chosen base makes the error table land where the alive pointer said, you have independent confirmation. Lab L28's blob carries a known base to recover.
:::

## I18. The firmware image memory map

![I18. Firmware image memory map: load address, code, data, vectors, MMIO](../illustrations/I18-firmware-image-memory-map.svg)

::: notes
This illustration is the output of the identify-and-load stage: a memory map of the running firmware. At the bottom, the load address; above it the vector table, the code region, the read-only data with its strings and tables, the read-write data and BSS, and, separate from the image, the MMIO region where the hardware registers live.

Point out that the image on disk is not the full picture. The image holds code, read-only data, and initial values; the running firmware also has RAM for variables and a stack that the image does not contain, plus MMIO that is not memory at all but device registers. A good disassembly models all of these: you tell Ghidra that this range is code, that range is data, and that range is MMIO, so it does not try to disassemble registers as instructions.

The MMIO region is where the handler talks to the hardware MAC and to the DMA engine. Recognizing MMIO accesses is how you tell, statically, that a handler is touching the radio versus just computing. Lab L28 asks the learner to produce this map for the synthetic image.
:::

## Load the image in Ghidra

![D65. Loading a raw firmware image into Ghidra with a SLEIGH processor](../diagrams/D65-ghidra-sleigh-loading.mmd)

::: notes
Ghidra is the open-source disassembler and decompiler from the NSA, and it is the standard tool for this work because it is free, scriptable, and extensible to new processors. The diagram shows the load: import the carved code region as a raw binary, choose the processor (the SLEIGH language module), set the load address and endianness you recovered, and let auto-analysis run.

The load parameters are exactly the facts from the previous slides: architecture, endianness, base address. Get them right and Ghidra's analysis finds functions, builds call graphs, and decompiles to C-like pseudocode. Get the base wrong and references dangle; get the processor wrong and you get noise.

For the common Wi-Fi cores there is a wrinkle, the subject of the next slide: ARC and Xtensa are not in Ghidra's default processor set, so you need a community SLEIGH module. Cortex-M is built in, which is why the labs use an ARM-Thumb-shaped synthetic image: the tooling is available in-image without a rebuild.
:::

## SLEIGH describes an instruction set

- Ghidra ships many processors (ARM, x86, MIPS, PowerPC) but **not** ARC or Xtensa by default
- **SLEIGH** is Ghidra's processor-specification language; a `.slaspec` compiles to a `.sla`
- Community modules add exotic cores: `ghidra-xtensa`, ARCompact modules from published research
- Confirm processor support for your core before committing to Ghidra for it

::: notes
SLEIGH is what makes Ghidra extensible. It is a declarative language for describing an instruction set, its encodings, and their semantics; you write a `.slaspec`, compile it to a `.sla`, and drop it in Ghidra's Processors directory, and now Ghidra can disassemble and decompile that architecture.

This matters because the two most common Wi-Fi firmware cores are not built in. Ghidra ships ARM, x86, MIPS, PowerPC and more, but ARC and Xtensa are community additions. For Xtensa there are modules such as `ghidra-xtensa`, and more recent Ghidra releases have added Xtensa support; for ARC there is published work, including the 2021 SSTIC analysis of ARCompact Wi-Fi firmware, that provides a module. Verify current support before you commit, because it changes between Ghidra releases.

This is why Module 25 insisted on identifying the core first: the architecture decides whether you have a ready processor module or must install one. The labs sidestep it by using a Cortex-M-shaped image, so no extension is needed in the VM.
:::

## Map memory, MMIO, and symbols

- Tell Ghidra which ranges are code, data, and **MMIO** (not memory)
- Mark MMIO so it is not disassembled and so register accesses are visible
- Seed symbols from the protocol: name the command buffer, the ring, known SRAM pointers
- Every name you add from Module 25/26 makes the decompiler output readable

::: notes
Auto-analysis gives you functions; you give it meaning. The first job is the memory map from slide I18: define the code, data, and MMIO ranges. MMIO is the important one, because those addresses are device registers, not RAM. If Ghidra treats them as memory it may try to disassemble them or fold in wrong constants; marking them MMIO makes every register access show up as exactly that, which is how you spot a handler poking the DMA engine or the MAC.

Then seed symbols from everything you already know. Module 25's alive pointers name the error and event tables. Module 26's field map names the command buffer and its fields. Each name you attach turns an anonymous `DAT_0001a3f0` in the decompiler into `cmd_length` or `rx_ring`, and readability compounds: a well-named function makes its callers readable too.

This is unglamorous and decisive. The difference between an afternoon and a week on a handler is mostly how much context you fed the tool before reading the code.
:::

## Strings and the error table anchor the reading

- `strings` the code region: format strings, assertion messages, subsystem names
- The firmware's error table (Module 25 alive pointers) names its own subsystems
- A string referenced by a function often names that function's purpose
- Anchor unknown code to known names before reading control flow

::: notes
Before diving into control flow, harvest the free context. Firmware is full of strings: format strings for its event log, assertion messages naming a file and a check, subsystem tags. Each string that a function references is a clue to what that function does; a function that loads "scan" or "assoc timeout" is self-labeling.

Module 25's alive notification gave you the SRAM addresses of the error and event tables. Those tables are keyed by subsystem and often by source line, so decoding them names regions of the firmware: this cluster of functions is the MAC subsystem, that one is PHY. The error table is, in effect, a partial symbol table the firmware carries for its own debugging, and it works for you too.

The discipline is to name before you read. Every function you can label from a string or an error-table entry makes its neighbors readable, because the call graph propagates meaning. Only once the easy names are in place do you spend attention on the anonymous functions, which are now reachable from named ones. This is how a blob becomes a map.
:::

## Recover the command dispatch table

![D66. Dispatch table recovery: opcode to handler address](../diagrams/D66-dispatch-table-recovery.mmd)

::: notes
Here the interface work pays off. Firmware routes an incoming command by its opcode, and almost always through a table: an array indexed by opcode (or searched by opcode) whose entries are handler addresses. Recover that table and you have a map from every opcode Module 26 found on the wire to the exact function that processes it.

How to find it: the command-receive path reads the opcode from the header (you know its offset from the field map), then uses it to index or look up. In the disassembly that appears as a bounded index into an array of code pointers, or a switch the decompiler renders as a jump table. Follow the opcode from where the receive handler reads it to where it selects a function.

The class diagram shows the relationship: a dispatcher owns a table, each entry binds an opcode to a handler, each handler consumes a payload layout. Once you have it, you stop reading the firmware as a blob and start reading it as a set of named request handlers. Lab L28 recovers a small dispatch table from the synthetic image.
:::

## Name the handlers from the protocol

- Cross the recovered table with Module 26's opcode map: each address gets a name
- The handler for a known command (scan, set-channel) confirms the table is right
- An over-the-air opcode (beacon/IE parse) names your audit target
- Unknown opcodes with handlers are the interesting undocumented commands

::: notes
A table of addresses is not yet understanding; naming makes it one. You already have the opcode map from Module 26: opcode `0x04` group `0x01` is the set-channel command, and so on. Apply those names to the table entries, and the firmware's structure appears: here is the scan handler, here is the set-channel handler, here is the receive-frame handler.

The known commands validate the table. If the entry you labeled "set-channel" is a function that writes what look like channel registers in the MMIO region, your recovery is correct. If it does something unrelated, your table offset or load address is wrong, and you fix it now rather than after hours of misreading.

Two kinds of entry then stand out. The over-the-air parsers, the code that handles received management frames and their information elements, are your audit targets, because an attacker in range reaches them pre-authentication. And any opcode that has a handler but was not in the headers is an undocumented command worth understanding. Both are found by this cross-reference, not by reading the whole image.
:::

## I19. Dispatch table and call graph

![I19. The dispatch table and the call graph below one handler](../illustrations/I19-dispatch-table-callgraph.svg)

::: notes
Two views of the same recovery. On the left, the dispatch table: opcodes down one side, handler addresses down the other, the arrows the firmware follows to route a command. On the right, the call graph below one chosen handler: the parser calls a length check, a copy routine, an element iterator, each a function you can read or emulate.

The call graph is where the audit happens. The dispatch table gets you to the handler; the call graph shows what the handler does and, crucially, which helper does the risky work. A parser that calls a copy routine with a length drawn from the frame is the shape you are hunting. The illustration highlights that edge.

Encourage the class to think top-down: table to handler to the one or two helpers that touch attacker-controlled lengths and buffers. You do not read every function. You follow the data from the air, the field map's length and buffer fields, down the call graph to the place it is used, and you check that use. That is the whole audit method, and the next slides make it concrete with emulation.
:::

## Why emulate a single handler

- Static reading shows structure; emulation shows **behavior** on real inputs
- Running the whole firmware is impractical and needs the real hardware
- Emulating **one handler** isolates it: feed inputs, observe memory and registers
- It confirms your static reading and exposes missing checks on specific paths

::: notes
Static analysis can mislead. A decompiler's output is a model, and a subtle bounds check, or its absence on one branch, is easy to miss by eye. Running the code settles it. But you cannot easily run the whole firmware: it expects the real cores, the MMIO registers, the DMA engine, and precise timing. Booting it in a full-system emulator is a research project in itself.

The practical technique is to emulate just one function. You take the handler's bytes, load them into a CPU emulator, set up enough memory and registers for it to run, feed it an input, and watch what it does. This isolates the handler from the hardware it normally needs, because you stub whatever it touches.

The payoff is precise: you can drive the parser with a crafted length and watch whether it writes out of bounds, confirming or refuting the bug you suspected statically. It is the difference between "this looks unchecked" and "this writes past the buffer with input N." Unicorn is the tool, and the next slides build the harness.
:::

## A minimal Unicorn harness

![D67. Emulating one handler under Unicorn, step by step](../diagrams/D67-handler-emulation-unicorn.mmd)

::: notes
Unicorn is a lightweight CPU emulator, built from QEMU's core, that runs raw machine code for many architectures with a scriptable Python interface. It does not emulate a whole machine, just the CPU and memory you set up, which is exactly right for one handler.

The sequence diagram shows the harness. Create an emulator for the architecture. Map memory: a region for the code at its load address, a region for a stack, a region for the input buffer, and a region standing in for MMIO. Write the handler's bytes into the code region and your crafted input into the input region. Set registers: the stack pointer, and the argument registers that pass the input pointer and length per the calling convention. Then start emulation at the handler's entry and stop at its return.

Hooks are the observation: a memory-access hook logs reads and writes, and an invalid-access hook fires exactly when the handler steps out of bounds, which is the bug firing. The labs implement this; for the exotic cores Unicorn may lack support, so L29 uses either a tiny interpreter or Unicorn on a supported core.
:::

## I20. The emulation harness

![I20. The emulation harness: mapped regions, registers, hooks](../illustrations/I20-emulation-harness.svg)

::: notes
The illustration is the harness as a picture: the emulator in the middle, the mapped memory regions around it, code, stack, input buffer, MMIO stub, and the hooks tapping memory accesses and invalid accesses off to the side.

Three things are worth dwelling on. First, the regions are deliberately small and known, so any access outside them is immediately visible; that is why an out-of-bounds write is caught the instant it happens rather than corrupting something and failing later. Second, the MMIO stub is a fake: when the handler reads a register, you return a chosen value, so you control the environment and can steer the handler down the path you want to test. Third, the input buffer is where the crafted frame goes, and its size is the boundary the parser is supposed to respect.

This controlled box is what makes dynamic analysis safe and precise. Nothing real runs; the radio is never touched; you are exercising one function in a sandbox you fully observe. Lab L29 ships exactly this harness around a provided vulnerable parser.
:::

## Stub memory, registers, and MMIO

- Map only what the handler needs; leave the rest unmapped so stray accesses fault
- Set registers per the calling convention: argument pointers, length, stack pointer
- Stub MMIO reads to return chosen values; stub called helpers you do not want to run
- An unmapped-access fault is a signal, not just an error: it often *is* the bug

::: notes
A handler does not run in a vacuum; it expects an environment. Your job is to provide the minimum and fake the rest. Map the code, a stack, and the input buffer, and leave everything else unmapped on purpose, because an access to unmapped memory faults, and that fault is often the vulnerability announcing itself.

Registers follow the architecture's calling convention. If the handler takes a pointer to the frame and a length, you put those in the argument registers the ABI specifies and set a valid stack pointer. Get the convention wrong and the handler reads garbage arguments, so this is where knowing the architecture (slide 2) pays off again.

MMIO and helper calls you stub. When the handler reads a hardware register, your hook returns a value you choose, letting you drive it down a particular path. When it calls a helper you do not care about, you can skip or fake it. The art is stubbing enough to reach the code you want to test and no more, so the behavior you observe is the parser's own.
:::

## Drive the handler with crafted input

- Feed a well-formed frame first: confirm the handler parses it as expected
- Then vary the length and element fields the field map flagged
- Watch the memory hooks for a write past the input or output buffer
- The crafted input is a **test case**, not an exploit: it proves a bug class exists

::: notes
With the harness built, you drive the handler the way differential analysis drove the live protocol: start from known-good, then perturb. First feed a valid frame and confirm the handler walks it correctly and returns normally; this validates the harness itself. If a valid frame crashes, your setup is wrong, not the firmware.

Then push on the fields the field map marked dangerous: the length that says how many bytes follow, the element count, the sizes inside information elements. Make the length larger than the buffer, make an element claim more bytes than are present, nest elements deeper than expected. Watch the memory hooks. A read past the input buffer or a write past the output buffer is the bug.

Keep the framing exact: what you have produced is a test case that demonstrates a bug class, run against a parser in a sandbox. It is not an exploit against a device, and you do not develop it into one. The lab's provided parser has a specific, known flaw whose trigger the check confirms the learner found.
:::

## Audit a parser reachable over the air

- Target the receive-side parsers: beacon, probe response, association, information elements
- These run **before authentication** and are reachable by any device in range
- The whole of Part VII aimed you here: field map to dispatch table to this function
- Audit means **locate a bug class and its fix**, then disclose

::: notes
This is the handler that matters most, and the reason the course built the whole pipeline. A Wi-Fi device parses frames from the air before it trusts anyone: beacons to find networks, probe responses, association responses, and the information elements inside them. That code runs pre-authentication, and any device in radio range can send it arbitrary bytes. If it has a parser bug, that bug is remotely reachable by anyone nearby, which is the worst exposure in the stack.

You reached this function deliberately, not by luck: Module 26's field map told you which inputs come from the air, the dispatch table told you which function handles them, and the call graph told you which helper does the risky parsing. Now you read and emulate that helper for the bug classes on the next slides.

And you stop at the right place. Auditing means finding the flawed length check and describing the fix, then reporting it. It does not mean building something that uses the flaw against a real device.
:::

## The bug classes to look for

| Class | Shape in the code | Over-the-air trigger |
|---|---|---|
| Missing length check | copy/advance by a frame-supplied length | oversized IE length |
| Integer overflow | `len - k` or `a + b` wraps before a check | crafted length near 0 or max |
| Element confusion | wrong type handled by wrong parser | spoofed element id |
| Out-of-bounds read | iterate elements past the buffer end | truncated element |

::: notes
Firmware parser bugs are not exotic; they are the same classes as any C parser, which is good news because you already know them from Module 20. The table is your checklist for reading a handler.

A missing length check is the archetype: the handler copies or advances by a length taken from the frame without confirming it fits. An integer overflow is its sneakier cousin: a subtraction like `remaining - header_len` wraps to a huge value when `remaining` is small, defeating a later check. Element confusion comes from information elements: the frame claims an element is one type, the handler parses it as another, reading fields that are not there. An out-of-bounds read comes from iterating elements when the last one's claimed length runs past the end of the frame.

Every one of these maps to the FragAttacks and the 2022 mac80211 element bugs from Module 20, now one layer down in firmware. The method is the same: find where an air-supplied length or count drives a memory operation, and check the bound.
:::

## A length field that is trusted

```c
/* a deliberately vulnerable element parser (the Lab L29 audit target) */
void parse_ie(const u8 *frame, u16 frame_len) {
    u8 out[64];
    const u8 *p = frame;
    while (p < frame + frame_len) {
        u8 id = p[0], len = p[1];
        memcpy(out, p + 2, len);   /* BUG: len up to 255, out is 64 */
        handle(id, out, len);
        p += 2 + len;              /* and this can run past frame_len */
    }
}
```

::: notes
This is the whole lesson in nine lines, and it is Lab L29's audit target. The parser walks information elements: each is a one-byte id, a one-byte length, then `len` bytes of value. Two bugs hide in plain sight. The `memcpy` copies up to 255 bytes into a 64-byte stack buffer, a classic overflow driven entirely by a field from the air. And the advance `p += 2 + len` can step past `frame + frame_len`, so the loop reads out of bounds on the next iteration.

Both are reachable by any device that can send a frame with a crafted element, before authentication. Neither needs a sophisticated attacker; a malformed beacon triggers them. This is exactly the shape of real firmware and kernel parser CVEs.

You find this by reading, and you confirm it by emulation: feed a frame with `len = 200` and the memory hook reports a write past `out`. What you then write up is the bug class and the fix, not a weapon. The next slides are the fix and the disclosure.
:::

## Find the bug, do not build the weapon

- A test case that triggers the overflow in the sandbox is enough to prove the class
- Do **not** develop it into working code execution, and do **not** run it on a device
- Do **not** bypass signature verification to load a patched image
- If a step mainly helps an attacker, replace it with detection or mitigation

::: notes
State the boundary at the moment it is tempting to cross. You have found an overflow and shown it fires. The attacker's next steps, controlling the overwrite, defeating any mitigations, achieving code execution, running it against someone's device, are exactly where this course stops. They add nothing to the fix, they are dangerous to possess, and against a device you do not own they are illegal.

The discipline has a simple test, from the brief for this part: if a step mainly helps an attacker rather than a defender, replace it with detection or mitigation. Proving the bug class exists helps the vendor fix it. A reliable exploit helps only an attacker. So you produce the former and refuse the latter.

This is not timidity; it is professionalism. Security researchers are trusted with access precisely because they stop here. The remaining slides are the constructive half: how the bug becomes a fix and reaches users.
:::

## Detection and mitigation of the class

- **Detect**: fuzz the parser (Module 24) with sanitizers; emulate with bounds-checking hooks
- **Mitigate in firmware**: validate every length against the remaining buffer before use
- **Mitigate around it**: IOMMU limits a compromised radio's reach into host memory
- **Mitigate in product**: keep firmware updated; require signed images

::: notes
Turn the finding into defenses, which is what a report should recommend. Detection first: this bug class is exactly what fuzzing finds. Module 24's syzkaller and fuzzers, pointed at the parser with a sanitizer, would flag the overflow automatically; the same emulation harness with a bounds-checking hook is a targeted fuzzer for one handler. Recommending a fuzz target is often as valuable as the single bug.

Mitigation in the firmware is the real fix: before any `memcpy` or advance, check that the length fits in both the source remaining and the destination. One comparison per element closes the class, not just the instance.

Mitigation around the firmware matters because firmware fixes are slow to ship. The IOMMU (Module 20) bounds the damage a compromised radio can do to host memory. Signed images and prompt updates are the supply-chain defense. A good report gives the vendor the fix and gives operators the interim mitigations.
:::

## From a finding to a fix

- Write the fix: the bounds check the parser is missing, as a minimal patch
- For in-kernel SoftMAC parsers, this is a real upstream patch with a `Fixes:` tag (Module 24)
- For firmware, the vendor ships it in a signed update; you supply the analysis
- Verify the fix with the same emulation harness that found the bug

::: notes
The constructive climax. A good vulnerability report does not just describe a bug; it proposes the fix. For this parser the fix is the length check: before the `memcpy`, confirm `len` fits in `out` and that `p + 2 + len` stays within `frame + frame_len`; otherwise stop parsing. A few lines close both bugs.

Where the parser is in the kernel, on a SoftMAC device, you can write that patch yourself and send it upstream with a `Fixes:` tag and a clear changelog, exactly the Module 24 workflow. The community reviews and merges it, and it backports to stable kernels. Where the parser is in firmware, you cannot patch it, but your analysis is what lets the vendor write and sign the fix quickly.

Either way, verify. Rerun the emulation harness against the fixed parser and confirm the crafted input now parses safely. The harness that found the bug is also the regression test that proves the fix, which is a satisfying symmetry and good engineering.
:::

## The coordinated disclosure timeline

![D68. Coordinated disclosure timeline, from finding to public detail](../diagrams/D68-coordinated-disclosure-timeline.mmd)

::: notes
Disclosure is a process with a shape, and the diagram walks it. Day zero: you confirm the bug class in your sandbox and write it up, with version, trigger, impact, and the proposed fix. You contact the vendor through their security channel, a PSIRT address or a security.txt contact, and you share the report privately. You request a CVE, often through the vendor or a CNA.

Then a negotiated window, commonly around ninety days, during which the vendor confirms, develops a signed fix, and prepares to ship it. You stay in touch, answer questions, and verify their fix if they share it. Users of Wi-Fi firmware cannot patch it themselves, so the fix must reach them through an update before technical detail is public; this is why the firmware case leans toward the longer end of disclosure windows.

Only after the fix ships do you publish the technical detail, and even then you publish the bug class and the fix, not a weaponized exploit. The timeline protects users, credits the researcher, and improves the product. It is the whole point of doing this ethically.
:::

## Writing and shipping the backport

- A fix lands on the mainline tree first, then backports to stable and longterm kernels
- For firmware, the vendor backports across supported firmware branches
- Product teams track the fix into their own kernel and firmware (Module 23 maintenance)
- An SBOM (Module 20) tells you which products carry the vulnerable version

::: notes
A merged fix is not a shipped fix. Module 24 showed the upstream path; Module 23 and Module 20 showed the product and maintenance side, and a disclosure is where they meet. Once the kernel fix is on mainline, it backports to the stable and longterm trees, and product teams pull it into their own kernels. For a firmware fix, the vendor backports across the firmware branches their customers run, and each product team integrates the new signed image.

This is where the software bill of materials earns its keep. When a firmware or driver CVE lands, the question is "which of our products ship the affected version?" An SBOM for driver, firmware, and daemons answers it in minutes instead of weeks, and lets you prioritize the updates that matter.

The researcher's job largely ends at disclosure and verification, but understanding the downstream path makes for a better report: you can tell the vendor which branches are affected and the operator which products to update first.
:::

## Synthesis: one malformed element, air to handler

1. A device in range sends a beacon with a crafted information element
2. The radio's MAC accepts the frame; firmware's RX path delivers it to the IE parser
3. The parser trusts the element length and overflows a buffer, before any authentication
4. You found this by: field map (26) to dispatch table (27) to the parser, then emulation
5. You fix it with a bounds check and disclose it; the vendor ships a signed update

::: notes
Close the whole part by tracing one bug from the air to the fix, reusing every skill. The input is a single malformed element in a beacon, the most exposed input in Wi-Fi: unauthenticated, broadcast, parsed by every device that hears it. The radio accepts it because it is a well-formed frame; the firmware's receive path routes it to the element parser; the parser trusts the length and overflows.

Now retrace how you found it, because that is the exam of Part VII. Module 25 told you the parser lives in firmware and why. Module 26 recovered the protocol, mapped the fields, and flagged the length as attacker-controlled. Module 27 recovered the dispatch table to reach the handler, read it for the bug class, and emulated it to confirm. Then you wrote the fix and disclosed it.

One frame, every layer, from the air to a signed update, entirely on hardware you own, entirely to defend. That is the course's final synthesis and the standard for this work.
:::

## Source walk: tools and a handler

| Read or run | Question to answer |
|---|---|
| `readelf -h`, byte histogram | What architecture and endianness? |
| Ghidra load dialog | What base address and processor? |
| SLEIGH `.slaspec` for the core | Is the ISA supported, or must you add it? |
| the recovered dispatch table | Which handler serves the air-facing opcode? |
| the Unicorn harness (Lab L29) | Does the handler overflow on crafted input? |
| the proposed bounds-check patch | Does the fix hold under the same input? |

::: notes
Give pairs a row for twenty minutes. The walk spans the module: identify, load, extend, recover, emulate, fix. The thread is that each tool answers one question and hands its answer to the next, no tool does the whole job.

Emphasize that the labs make this concrete without any vendor firmware. L28 identifies and maps a synthetic Cortex-M-shaped image and recovers its small dispatch table, using pure Python plus `capstone` if the image provides it. L29 emulates the provided vulnerable parser, with a tiny interpreter or Unicorn, and confirms the overflow, then confirms the fix.

For learners who finish early: take a parser from `net/mac80211` that handles elements, such as the beacon or association element parsing, and apply the same bug-class checklist to real, readable kernel code. The SoftMAC case is where a motivated engineer can actually write and send the upstream fix.
:::

## Common mistakes

- Committing to an architecture or load address before confirming by decode fit
- Disassembling the container header or a data region as code
- Reading the whole image instead of following the air-reachable opcode to its handler
- Mistaking a decompiler's model for ground truth; not confirming by emulation
- Developing a proof of concept into a working exploit "to be sure"
- Publishing technical detail before the signed fix has shipped

::: notes
Ask for experiences. The identify mistakes, wrong architecture, wrong base, disassembling data, are the ones that waste the most time and produce the most confident nonsense; the fix is always decode fit and cross-reference consistency before committing.

The scope mistake, reading the whole image, is how an audit becomes endless. Follow the specific air-reachable opcode to its handler; do not boil the ocean.

The last two are the ethics mistakes, and they are the ones that matter beyond the lab. "Weaponizing to be sure" is never necessary; a sandboxed test case proves the class. And publishing before the fix ships leaves users, who cannot patch firmware themselves, exposed. The labs rehearse the right habits: synthetic targets, sandboxed confirmation, fix-and-disclose.

Labs L28 (45 min) and L29 (45 min) follow. L29's check confirms the learner located the injected bug and that the proposed fix holds.
:::

## Summary and review questions

Identify the core, load and map the image, recover the dispatch table, emulate the handler, audit the air-facing parser for a bug class, and disclose the fix.

1. How do you confirm an architecture and load address without a datasheet?
2. Why is ARC or Xtensa a problem for Ghidra, and what is SLEIGH?
3. What does the dispatch table give you, and how do you name its entries?
4. Why emulate one handler instead of running the firmware?
5. Name two parser bug classes and the single check that closes the first one.
6. State what an audit produces and what it must never produce.

::: notes
**Answers**

1. Decode fit: try a candidate architecture and keep the one that yields clean functions and a reset vector pointing into code; choose the base that makes internal pointers resolve, and cross-check against known SRAM addresses from the alive notification.
2. Ghidra does not ship ARC or Xtensa by default; SLEIGH is its processor-specification language, so a community `.slaspec` compiled to `.sla` adds the core.
3. A map from each opcode to its handler address; name entries by crossing the table with Module 26's opcode map, validating with known commands.
4. Running the whole firmware needs the real hardware and timing; emulating one handler isolates it so you can feed inputs and observe memory and registers, confirming the static reading.
5. Missing length check and integer overflow (also element confusion, out-of-bounds read). The fix for the first: validate the length against both the source remaining and the destination size before copying or advancing.
6. It produces a located bug class and its fix, reported through coordinated disclosure. It must never produce a working exploit, a signature bypass, or steps to run modified firmware on a device.
:::
