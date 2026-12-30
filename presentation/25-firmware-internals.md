---
module: 25
title: Wi-Fi firmware internals
part: VII
minutes: 150
slides: 28
labs: L24, L25
kernel: 7.3
---

## What does the firmware decide that the host cannot? {.talk}

After this module you can:

- name the chip resources the firmware owns: cores, SRAM, DMA, shared window
- read an iwlwifi, ath10k, or mt76 firmware file as a container of typed sections
- follow the boot, "alive," command, and event protocol across the boundary
- explain devcoredump recovery and the attack surface that offload creates

::: security
**Legal frame, stated once and enforced by every lab.** This part analyzes firmware for hardware the engineer **owns**, for interoperability, maintenance, and security only. Firmware is **never redistributed**; labs read `/lib/firmware` on the learner's own machine or a synthetic fixture. Findings follow coordinated disclosure. The legal basis is EU Directive 2009/24/EC Article 6 (decompilation for interoperability) and, in the US, 17 U.S.C. 1201(f) (reverse engineering for interoperability), 1201(j) (security testing), and the triennial good-faith security-research exemption (37 C.F.R. 201.40). This is verification item V26.
:::

::: notes
This is the companion to Module 16. Module 16 asked what to know before choosing a chip; this module opens the chip. The thread for the three modules of Part VII: *the firmware is a second computer on the board, running its own program, and most of the real-time MAC lives there.* The host driver is a client of that computer.

Read the legal callout aloud and leave it on screen for a moment. It is not boilerplate. Every lab in this part generates its own synthetic blob or reads the learner's own `/lib/firmware`; none ships a vendor image. The same callout opens Modules 26 and 27, and the labs check for it (V24-V26 in the register). The point is cultural as much as legal: we learn to *find and report* flaws, never to weaponize them.

Code shown is Linux 7.3. Firmware ABIs are vendor-defined and change between images; the driver headers are the reference, not a datasheet.
:::

## The chip is a small computer behind the bus {.talk}

![D57. Chip hardware model: cores, SRAM, DMA, and the shared memory window](../diagrams/D57-chip-hardware-model.mmd)

::: notes
Keep this diagram in view for the whole first half. A modern Wi-Fi chip holds one or more RISC cores, on-die SRAM, a DMA engine, the MAC and PHY hardware, and a bus interface to the host. The firmware is the program those cores run out of SRAM.

The host never touches the cores directly. It reaches them through a shared memory window and a doorbell: the host writes a command into memory the chip can read, then rings a register; the chip writes an event back and raises an interrupt. On PCIe this window is device memory mapped into the host; on USB and SDIO it is a message channel. Everything in Modules 26 and 27 is about recovering what travels through that window and what the cores do with it.

The MAC and PHY blocks are fixed-function hardware. The firmware sequences them with microsecond timing that no general-purpose OS can guarantee, which is the subject of the next two slides.
:::

## The real-time MAC must run on-chip {.talk}

The 802.11 MAC has deadlines the host bus cannot meet:

| Event | Budget | Who must react |
|---|---|---|
| SIFS before ACK | 10 us (2.4/5 GHz) | on-chip MAC |
| Block Ack after A-MPDU | within SIFS | on-chip MAC |
| EDCA backoff slot | 9 us | on-chip MAC |
| Beacon TBTT | exact, every ~100 ms | firmware timer |

::: notes
A Short Interframe Space is 10 microseconds in 2.4 and 5 GHz, 16 in 6 GHz. The receiver of a unicast data frame must start its acknowledgment exactly one SIFS later. A PCIe round trip plus an interrupt plus a Linux softirq is tens of microseconds on a good day and hundreds under load. The host cannot be in that loop.

So the hardware MAC, sequenced by firmware, owns everything with a hard deadline: ACK and Block Ack generation, backoff and the network allocation vector, the transmit opportunity, and beacon timing. The host owns everything slow: association policy, key management, scanning decisions, and power-state requests.

This division is the single most useful fact in the module. When you debug "why did the frame not get acknowledged," the answer is almost never in `net/mac80211`; it is below the command interface, in firmware you did not write. That is exactly why reverse engineering is sometimes the only way to understand a bug.
:::

## SoftMAC and FullMAC draw the line differently

- **SoftMAC** (iwlwifi, ath10k, mt76): firmware does the real-time MAC; mac80211 runs the MLME on the host. You can read and patch the management logic.
- **FullMAC** (brcmfmac, most mwifiex): firmware runs the MLME too; the host sends high-level commands. More is opaque.
- The command interface is wider for SoftMAC and narrower, higher-level for FullMAC

::: notes
Module 1 introduced this split; here it decides how much firmware you must reverse to answer a question. On a SoftMAC device, association, element parsing, and key installation are in `net/mac80211`, readable and patchable. The firmware handles frames, rates, and aggregation. On a FullMAC device such as a brcmfmac part, the firmware runs the full MLME: it parses beacons and association responses itself, and the host sends `connect`-style commands and receives events.

The consequence for security is direct. A pre-authentication parser bug on a SoftMAC device may be in the kernel, where it is visible and fixable by the community. The same bug class on a FullMAC device is inside the firmware, reachable over the air, and fixable only by the vendor. Module 20's attack-surface analysis and this part's reverse engineering both lean on knowing which side of the line a parser sits on.
:::

## The cores are small RISC machines

Common firmware cores, by family:

| Driver / chip family | Core family commonly reported |
|---|---|
| ath9k, ath10k (older QCA) | Xtensa (Tensilica) |
| Intel iwlwifi | ARC (two cores: LMAC and UMAC) |
| Newer QCA, some MediaTek | ARC or ARM Cortex-M/R |
| Some combo parts | Cortex-M/R |

::: pitfall
These are *reported* from public reverse-engineering work, not from a datasheet. Confirm per device; never assume from the brand.
:::

::: notes
The cores are not application processors. They are microcontroller-class RISC machines chosen for low power and small area: Tensilica Xtensa, Synopsys ARC (ARCompact and later), and ARM Cortex-M or Cortex-R. Intel's Wi-Fi firmware is widely reported to use two ARC cores, which the driver still calls LMAC (lower MAC) and UMAC (upper MAC); the alive notification carries separate version and debug pointers for each (`struct iwl_lmac_alive`, `struct iwl_umac_alive` in `fw/api/alive.h`).

Why does the core family matter? Because Module 27 must load the image into a disassembler, and ARC and Xtensa are not in Ghidra's default processor set. You will need a community SLEIGH module, so you must identify the core first.

The honest position: these pairings come from community work, not vendor documentation. The next slide gives the method to confirm one rather than trusting a table.
:::

## Confirm the core before you trust a table

Method, in order of confidence:

1. If the image is ELF, `readelf -h` gives `e_machine` directly
2. Otherwise, look for an instruction-decode fit: load into Ghidra and try candidate processors; the one that produces clean functions wins
3. Cross-check the reset vector and calling convention against the ISA manual
4. Only then name the core

::: notes
Reverse engineering starts with humility about the architecture. A wrong guess wastes hours producing plausible-looking garbage, because many RISC encodings are dense enough that a bad decoder still yields instructions.

Most Wi-Fi firmware is raw binary, not ELF, so `e_machine` is rarely available. The reliable signal is instruction-decode fit. Load the blob at a guessed base, point Ghidra at a candidate processor (ARC, Xtensa, Cortex-M), and look at the result: correct architecture gives tidy function prologues, consistent register use, and a reset vector that points into code. The wrong one gives branches into the middle of data and nonsensical stacks.

String and constant patterns help: Xtensa and ARC toolchains leave recognizable prologues. Public write-ups, such as the 2021 SSTIC analysis of ARCompact Wi-Fi firmware, document the signatures. Module 27 turns this into Lab L28.
:::

## The shared memory window is the whole interface {.talk}

![I16. The shared host/firmware memory window: command ring, event ring, doorbell](../illustrations/I16-shared-memory-window.svg)

::: notes
This illustration is the mental model for all of Part VII. The host and the firmware share a region of memory. Within it sit a command ring (host writes, firmware reads), an event or response ring (firmware writes, host reads), and data buffers for frames. Two doorbell registers signal "I put something in the ring" in each direction, and an interrupt wakes the reader.

On a PCIe device such as an iwlwifi or ath10k card, the rings are in host DRAM and the device reads them by DMA, using addresses the host programmed. On a USB device the same logical rings are carried as bulk transfers; on SDIO, as block transfers to function addresses. The logical picture is identical, which is why one dissector (Module 26) can target the protocol regardless of bus.

Every command enum, every event, every firmware handler you recover in the next two modules is reached through this window. Lab L25 parses a snapshot of a command ring.
:::

## DMA, doorbells, and the mailbox

- The device owns a **descriptor ring**; each entry points to a host buffer by physical address
- The host **rings a doorbell** register to publish new entries; the device raises **MSI-X** or a bus interrupt back
- A small **mailbox** or scratch register carries boot state and the handshake
- Without an **IOMMU**, the device can DMA to *any* host address (Module 20)

::: notes
The transmit and receive paths of Module 8 and Module 9 end at a DMA descriptor. Here is the other side of that boundary. The device reads descriptors and buffers from host memory at addresses the driver wrote; it never issues a `read()`. The doorbell is a write to a device register that tells the device a new descriptor index is valid; the completion is an interrupt.

The mailbox deserves attention for reverse engineering. During boot, before the full command protocol exists, the host and the bootloader exchange state through a handful of scratch registers: iwlwifi watches a status word, ath10k uses the Bootloader Messaging Interface. Those registers are the first thing you observe when you trace a cold start.

The security note is the one from Module 8, seen from the device: a DMA-capable device with compromised firmware and no IOMMU reads and writes all of host memory. The IOMMU is the mitigation, and Module 27 returns to it.
:::

## A firmware file is a container, not an image

- `request_firmware()` loads a file from `/lib/firmware` by name
- The file is rarely a flat image; it is a **container** of typed sections
- Sections include code for each core, data, calibration defaults, debug tables, version, and a signature
- Three container styles cover most devices: TLV (iwlwifi), magic+IEs (ath10k), and name lists (brcmfmac)

::: notes
When you see `iwlwifi-so-a0-gf-a0-83.ucode` or `firmware-6.bin`, you are not looking at something you can load into a disassembler whole. It is an archive. The driver walks it, finds the sections it needs, and copies code images into device SRAM one at a time.

That matters twice. For Module 25, understanding the container tells you what the firmware is made of: how many code images, where calibration lives, whether it is signed. For Modules 26 and 27, you must *carve* the right section before any disassembly; loading the container header as code is a classic beginner error.

The next three slides open the two container formats you will meet most, using the real driver headers as the authority. The lab L24 parses a synthetic container built in the same TLV style, so no vendor file is ever touched.
:::

## iwlwifi firmware is a TLV stream

```c
/* drivers/net/wireless/intel/iwlwifi/fw/file.h, Linux 7.3 */
#define IWL_TLV_UCODE_MAGIC  0x0a4c5749   /* "IWL\n" */

struct iwl_tlv_ucode_header {
    __le32 zero;          /* 0 distinguishes TLV from the old v1/v2 header */
    __le32 magic;         /* IWL_TLV_UCODE_MAGIC */
    u8     human_readable[64];
    __le32 ver, build;
    __le64 ignore;
    u8     data[];        /* a stream of struct iwl_ucode_tlv */
};
struct iwl_ucode_tlv { __le32 type; __le32 length; u8 data[]; };
```

::: notes
The header begins with a zero word, then the magic `0x0a4c5749` ("IWL\n"), then a 64-byte human-readable version string you can `strings` out of any image. After it comes a flat stream of type-length-value records. `iwl_parse_tlv_firmware()` in `iwl-drv.c` walks them while `len >= sizeof(*tlv)`, reads `type` and `length`, and aligns each record up to a multiple of four with `ALIGN(tlv_len, 4)`.

The types are the enum `iwl_ucode_tlv_type`: `IWL_UCODE_TLV_SEC_RT` is the runtime firmware code, `IWL_UCODE_TLV_SECURE_SEC_RT` its signed form, `IWL_UCODE_TLV_FW_VERSION`, `IWL_UCODE_TLV_API_CHANGES_SET`, and debug-address types that point into SRAM. There are dozens; the driver ignores unknown types, which is how new images stay loadable on old drivers.

TLV is the friendliest container to reverse because it is self-describing. Lab L24 builds and parses a synthetic TLV blob with the same shape.
:::

## I15. The TLV container, section by section

![I15. An annotated firmware TLV container: header, typed records, alignment, signature](../illustrations/I15-firmware-tlv-container.svg)

::: notes
Walk the illustration left to right as the driver does. First the fixed header: zero word, magic, version string, numeric version and build. Then the record stream. Each record is a four-byte type, a four-byte length, then `length` bytes of payload, padded so the next record starts on a four-byte boundary. Payloads are code images, data, calibration, command-version tables, and debug pointers.

The signature is itself carried as records (the `SECURE_SEC_*` and related types), covering the code so the device can verify it before execution. For reverse engineering the signature is a boundary: you can read everything, but you cannot produce a new image the device will accept, and this course never tries to.

Note the human-readable string near the front. It is the fastest way to confirm which image you have, and `strings -n 8 image.ucode | head` shows it without any parsing. Lab L24's check verifies that the learner's parser found each record's offset and type.
:::

## ath10k uses a magic and information elements

```c
/* drivers/net/wireless/ath/ath10k/hw.h, Linux 7.3 */
#define ATH10K_FIRMWARE_MAGIC  "QCA-ATH10K"      /* NUL included */
struct ath10k_fw_ie { __le32 id; __le32 len; u8 data[]; };
enum ath10k_fw_ie_type {
    ATH10K_FW_IE_FW_VERSION = 0, ATH10K_FW_IE_TIMESTAMP = 1,
    ATH10K_FW_IE_FEATURES = 2, ATH10K_FW_IE_FW_IMAGE = 3,
    ATH10K_FW_IE_OTP_IMAGE = 4, ATH10K_FW_IE_WMI_OP_VERSION = 5,
    ATH10K_FW_IE_HTT_OP_VERSION = 6, ATH10K_FW_IE_FW_CODE_SWAP_IMAGE = 7,
};
```

::: notes
`firmware-N.bin` (N is the API level, up to `firmware-6.bin`) starts with the magic string `QCA-ATH10K` including its NUL, then a stream of information elements that look like the TLVs you just saw: a 32-bit id, a 32-bit length, and a payload. `ath10k_core_fetch_firmware_api_n()` in `core.c` compares the magic, then walks the IEs.

The multi-image idea lives here. `ATH10K_FW_IE_FW_IMAGE` is the main firmware; `ATH10K_FW_IE_OTP_IMAGE` is the one-time-programmable image that runs first to apply calibration; `ATH10K_FW_IE_FW_CODE_SWAP_IMAGE` is code paged in and out because SRAM is too small for all of it. `ATH10K_FW_IE_WMI_OP_VERSION` tells the host which command dialect the firmware speaks.

The practical lesson: one file holds several distinct programs. When Module 27 loads an ath image, it carves the right IE and knows whether it is looking at OTP boot code or the running firmware.
:::

## Board data, calibration, and NVMEM

- `board-2.bin` (magic `QCA-ATH10K-BOARD`) holds **per-board** RF data, selected by name
- Its elements (`ATH10K_BD_IE_BOARD_NAME`, `ATH10K_BD_IE_BOARD_DATA`) pick the right calibration
- Intel ships PNVM and reads factory calibration from on-module NVMEM/OTP
- brcmfmac loads a separate **NVRAM** text file and a `.clm_blob` regulatory blob

::: notes
Code is only half of what the firmware needs. The radio must be calibrated for the specific board: antenna layout, power tables, frequency trim. That data is kept apart from the firmware so one firmware image serves many boards.

ath10k keeps it in `board-2.bin`, itself a container with the magic `QCA-ATH10K-BOARD` and board IEs; the driver matches `ATH10K_BD_IE_BOARD_NAME` against the device and loads the matching `ATH10K_BD_IE_BOARD_DATA`. Intel splits it into PNVM (platform NVM, delivered as its own TLV blob) plus calibration read from the module's NVMEM or OTP. brcmfmac, a FullMAC family, pairs each firmware with an NVRAM text file of key-value settings and a `.clm_blob` holding regulatory limits (`firmware.h`, `MODULE_FIRMWARE(... ".clm_blob")`).

For bring-up (Module 23) a missing or mismatched board file is a top cause of "device loads but the radio is deaf." For reverse engineering, calibration data is the least interesting section and often the largest.
:::

## Signatures gate execution, not reading

- Modern firmware sections are **signed**; the device verifies before it runs them
- iwlwifi carries signed code as `IWL_UCODE_TLV_SECURE_SEC_*` records plus key tables
- A chain of trust often runs ROM to bootloader to runtime firmware (secure boot)
- You may **read and analyze** a signed image you own; you cannot forge one, and this course never tries

::: security
Analysis is reading. Running modified firmware on a device is out of scope: it is both a legal and a safety line, and no lab crosses it.
:::

::: notes
Signing exists so that only vendor-approved firmware runs on the radio, which is also a regulatory requirement (the radio's power and channel behavior must not be user-modifiable; Module 14 and Module 23). The device's mask ROM verifies the first stage, which verifies the next, down to the runtime image. iwlwifi's `SECURE_SEC_RT` records and the fseq/PNVM version TLVs are part of this.

The reverse-engineering boundary is clean and worth stating to the class explicitly. Reading a signed image you own, to understand or audit it, is lawful interoperability and security work. Producing a modified image the device will accept is a different act: it defeats the signature, it may break regulatory compliance, and it is outside both the legal exemptions we rely on and this course. We find bugs and report them; the vendor ships the fix in a signed update.

This is why Module 27 audits a parser but never shows a working exploit or a signature bypass.
:::

## Boot runs from ROM to "alive" {.talk}

![D58. Boot and the alive handshake, from power-on to the ready event](../diagrams/D58-boot-alive-handshake.mmd)

::: notes
Cold start is a sequence you can observe end to end, and Lab L27 captures a piece of it. Power and reset release the cores, which run mask-ROM boot code. The host, through the bus and the mailbox, pushes the first image: iwlwifi loads the init image, ath10k uses the Bootloader Messaging Interface (`BMI_WRITE_MEMORY`, `BMI_EXECUTE`, `BMI_DONE` in `bmi.h`) to place and launch code.

The firmware then signals that it is up. iwlwifi sends an **ALIVE** notification; `fw/api/alive.h` defines `IWL_ALIVE_STATUS_OK` as `0xCAFE` and `IWL_ALIVE_STATUS_ERR` as `0xDEAD`. ath10k waits for `WMI_SERVICE_READY_EVENTID` and then `WMI_READY_EVENTID`. Only after that does the normal command protocol work.

The alive notification is a reverse-engineering gift: `struct iwl_lmac_alive` carries `error_event_table_ptr` and `log_event_table_ptr`, the SRAM addresses of the firmware's own error and event logs. The host is handed a map into firmware memory on every boot.
:::

## Commands go down, events come up

![D59. The host command and event protocol over the shared ring](../diagrams/D59-host-command-event.mmd)

::: notes
Once alive, the two sides speak a request/response-plus-notification protocol. The host builds a command, writes it into the command ring, and rings the doorbell. The firmware executes it and either returns a response with the same sequence number or, independently, emits a notification such as a received frame or a statistics update.

In iwlwifi the send path is `iwl_trans_send_cmd()`; the sequence number lets the driver match a response to its command. In ath10k the same role is played by WMI commands and events over the HTT/WMI channels. In mt76 it is the MCU protocol.

The key property for reverse engineering is that this protocol is *symmetric and self-identifying*: every message has an opcode and, for commands, a sequence number. If you can see the ring (drgn, Module 26) or the bus (usbmon), you can enumerate the opcodes by watching traffic. That is precisely what Modules 26 does, and the next slide shows the header the opcodes live in.
:::

## One header carries the opcode and group

```c
/* drivers/net/wireless/intel/iwlwifi/fw/api/cmdhdr.h, Linux 7.3 */
struct iwl_cmd_header {
    u8     cmd;        /* opcode */
    u8     group_id;   /* command group */
    __le16 sequence;   /* driver-chosen; bit 15 set => fw-originated */
};
/* wide header adds: __le16 length; u8 reserved; u8 version; */
static inline u32 iwl_cmd_id(u8 opcode, u8 grp, u8 ver)
{ return opcode + (grp << 8) + (ver << 16); }
```

::: notes
Every iwlwifi command and every response begins with this header. `cmd` is the opcode, `group_id` groups related opcodes (PHY, MAC, scan, data-path), and `sequence` is chosen by the driver so it can pair a response to a request. The comment in the header spells out one rule you will use when reverse engineering: the firmware sets bit 15 of `sequence` when the message is unsolicited, that is, a notification rather than a response. So you can tell commands from events by one bit.

The wide header adds a length and a version, which lets the firmware evolve a command's payload while old opcodes keep working; `IWL_UCODE_TLV_CMD_VERSIONS` in the image declares which version each opcode expects.

When you watch the ring in Lab L26, this is the structure you will label first: two bytes of identity, two bytes of sequence, then payload. Recovering the opcode map is recovering the enum behind `cmd` and `group_id`.
:::

## WMI and MCU say the same thing differently

| Family | Command channel | Header field for the opcode |
|---|---|---|
| iwlwifi | host commands | `iwl_cmd_header.cmd` + `group_id` |
| ath10k | WMI over HTT | `wmi_cmd_hdr.cmd_id` (low 24 bits) |
| mt76 | MCU | `mt76_connac2_mcu_txd.cid` / `ext_cid` |

```c
/* ath/ath10k/wmi.h */ struct wmi_cmd_hdr { __le32 cmd_id; /* ... */ };
/* mediatek/mt76/mt76_connac_mcu.h */ struct mt76_connac2_mcu_txd {
    __le32 txd[8]; __le16 len; __le16 pq_id; u8 cid; u8 pkt_type; /* ... */ };
```

::: notes
Three vendors, one idea. ath10k wraps commands in `struct wmi_cmd_hdr`, whose `cmd_id` holds the opcode in the low 24 bits (`WMI_CMD_HDR_CMD_ID_MASK 0x00FFFFFF`) and a privilege field in the top byte. mt76 prefixes an MCU message with `struct mt76_connac2_mcu_txd`, an eight-word hardware transmit descriptor followed by a length, a command id `cid`, an extended id `ext_cid`, and a sequence `seq`.

The shapes differ but the fields you need are the same every time: an opcode, a length, a sequence, and a payload whose layout depends on the opcode. A reverse engineer learns to find those four fields in any new protocol, which is the generalization Module 26 teaches with differential analysis.

Note that mt76's descriptor is literally the chip's TX descriptor reused to carry control messages: the command path and the data path share hardware. That reuse is common and worth recognizing when a capture shows "frame-like" headers on control traffic.
:::

## Transmit crosses the boundary as a descriptor

- mac80211 hands the driver a frame plus `ieee80211_tx_info` (Module 8)
- The driver writes a **TX descriptor**: buffer address, length, station and key index, rate or "firmware decides"
- The firmware performs encryption, sequence numbering, aggregation, and ACK handling on-chip
- Completion returns rates tried, ACK status, and signal, feeding `ieee80211_tx_status_ext()`

::: notes
This is Module 8's DMA-descriptor slide from the firmware's side. The host has already chosen the queue, the key index, and perhaps the rate; it writes a descriptor that references the frame in host memory and names a station and key by their device-side indices. Those indices were set up earlier by the station and key commands, which is why the fast path needs an *uploaded* station.

From there the firmware does the real-time work the host cannot: it may add the CCMP or GCMP header and encrypt (if the key lives in hardware), assign the sequence number, decide aggregation into an A-MPDU, transmit, handle retries, and collect the Block Ack. Then it writes a completion the driver turns into a TX status.

For reverse engineering, the descriptor format is device-specific and one of the first things you recover, because it is the densest, most frequently used structure on the interface. Lab L26's synthetic protocol includes a transmit-style command.
:::

## Receive returns as a notification

- The firmware DMAs the received frame into a host buffer and emits an **RX notification**
- The notification carries signal, rate, decryption state, link id, and flags (`ieee80211_rx_status`, Module 9)
- For SoftMAC, mac80211 then runs the receive handler chain on the host
- For FullMAC, firmware has already parsed management frames; the host gets higher-level events

::: notes
On receive the roles flip. The firmware's RX path validates the frame against the hardware MAC, may decrypt it, and DMAs it into a host buffer, then raises an RX notification whose sequence number has bit 15 set (the "unsolicited" bit from two slides ago). The notification fills the fields Module 9's `ieee80211_rx_status` needs: signal strength, PHY rate, whether decryption succeeded, which link it arrived on for MLO.

The SoftMAC/FullMAC line reappears. A SoftMAC device delivers the raw 802.11 frame and lets `net/mac80211/rx.c` do duplicate detection, reordering, and defragmentation. A FullMAC device has already handled the management frames in firmware and delivers events: "connected," "disconnected," "roamed."

This asymmetry is why pre-authentication parser bugs matter so differently by family, and why Module 27's audit targets a *receive-side* parser: that is the code an attacker in radio range reaches first.
:::

## When firmware dies: devcoredump {.talk}

![D60. Firmware crash to devcoredump to recovery](../diagrams/D60-firmware-crash-recovery.mmd)

::: notes
Firmware crashes. A watchdog fires, an assertion trips, or the host notices the error status word. When it does, the kernel's devcoredump facility captures a snapshot so the failure can be diagnosed after the fact.

The driver gathers firmware memory and register state and calls `dev_coredumpsg()` (iwlwifi does this in `fw/dbg.c`), which exposes the dump at `/sys/class/devcoredump/devcd*/data`. You read it once; reading or writing deletes it, and it also times out. `iwl_fw_error_dump` is the iwlwifi container format inside that blob.

The alive notification's SRAM pointers pay off here: `error_event_table_ptr` and `log_event_table_ptr` tell the driver where the firmware's own error log and event ring live, so the dump includes the firmware's last words. Lab L25 parses a synthetic devcoredump with that structure and recovers the last commands before a crash, exactly as a field diagnosis would.
:::

## Firmware logs and assertions

- The alive notification hands the host SRAM addresses of the firmware's **error** and **event** logs
- `struct iwl_lmac_alive` / `iwl_umac_alive`: `error_event_table_ptr`, `log_event_table_ptr`, `error_info_addr`
- An assertion writes a code and a line reference into the error table
- `/sys/kernel/debug/iwlwifi/.../fw_dbg_collect` triggers a dump on demand (debug only)

::: notes
The firmware keeps a running event log and an error table in SRAM, and the alive notification tells the host exactly where. `struct iwl_lmac_debug_addrs` in `fw/api/alive.h` lists `error_event_table_ptr` (the error log) and `log_event_table_ptr` (the LMAC event log); the UMAC equivalent gives `error_info_addr`. When firmware asserts, it writes an error code, often a filename hash and line number, into that table before it stops.

This is how vendors and community alike read firmware failures without source: the error table format is stable enough to decode an assertion into "which subsystem, which check." The devcoredump captures the table; a decoder maps the code.

For the course, two takeaways. First, the firmware is more observable than it looks, by design, for debugging. Second, those same debug pointers are a starting map for the reverse engineer in Module 27: they name regions of SRAM and give addresses to anchor a disassembly.
:::

## Recovery: what the host can and cannot do

- The host can **reload** firmware and **reconfigure** state: this is `ieee80211_restart_hw()` from Module 7
- It replays interfaces, keys, and stations from its own copy of the state
- It **cannot** recover in-flight frames, exact counters, or anything only firmware held
- Packet-number continuity across a restart is a correctness and security concern (Module 8)

::: notes
Module 7 covered hardware restart from the mac80211 side; here is what it means below the interface. After a firmware crash the host has a devcoredump and a dead radio. Recovery is a full reload: push the firmware image again, wait for alive, then replay every piece of state the host still remembers, because the host is the authority for configuration while the firmware is the authority for real-time MAC.

What is lost is everything only the firmware held: frames in its transmit queues, precise statistics, and the hardware packet-number counters if the device owned them. The packet-number case is the subtle one. If the device kept the CCMP or GCMP transmit counter and it resets to zero on reload while the key stays the same, a packet number is reused, which breaks the cipher. Drivers handle this by rekeying or by owning the counter on the host; it is security-critical code.

Users see recovery as a brief disconnect. Engineers should see it in the logs and ask why it happened.
:::

## Offload moves code behind the boundary

- Each offload (Module 16.7) moves a function into firmware: crypto, aggregation, scan, roaming, encapsulation
- Behind the boundary it is **less observable** and **patchable only by the vendor**
- Pre-authentication parsers that move into firmware become **remote** attack surface
- The trade is real-time performance and host CPU against transparency and control

::: notes
Offload is the theme that ties Part VII to Part V. Every capability the host hands to firmware buys performance and costs visibility. Crypto offload keeps keys off the host CPU but puts the cipher in code you cannot read. Scan and roaming offload save power but move decision logic into firmware. Encapsulation offload (Module 8's 802.3 path) means the host never builds the 802.11 header, so a monitor interface on the same device cannot show it.

The security consequence is the one Module 20 raised: as parsers move into firmware, pre-authentication attack surface moves with them, out of the community's sight and into vendor-only maintenance. A beacon or association parser in firmware, reachable by any device in range, is exactly the kind of target the next two modules teach you to find and report.

This is not an argument against offload. It is an argument for being able to reverse and audit what you offloaded, which is the skill of Modules 26 and 27.
:::

## The firmware attack surface, mapped

| Entry | Who can reach it | Example target |
|---|---|---|
| Over the air, pre-auth | any device in range | beacon/IE parser, probe response parser |
| Host command interface | compromised host/driver | command handler, length fields |
| DMA without IOMMU | compromised firmware | all of host memory |
| Firmware update channel | supply chain | signature verification |

::: notes
Pull the threads together into one map, which is also the agenda for Modules 26 and 27. The highest-value surface is pre-authentication and over the air: code that runs on a beacon or probe response before any handshake, reachable by anyone in radio range, now often in firmware. That is what Module 27's audit targets.

The host command interface matters in a different threat model: a compromised driver or host attacking the firmware, or a confused-deputy bug where a host-supplied length is trusted by a firmware handler. DMA without an IOMMU is the firmware-to-host direction. The update channel is the supply-chain concern: the signature check is the whole defense, so it must be correct.

The defensive framing holds throughout. We map this surface to *audit and harden* it: enable the IOMMU, keep firmware updated, require signed images, and report parser bugs through coordinated disclosure. Nothing here is a recipe for attacking a device you do not own.
:::

## Source walk: the headers are the authority

| Read | Question to answer |
|---|---|
| `intel/iwlwifi/fw/file.h` | What TLV types make up an image? |
| `intel/iwlwifi/fw/api/cmdhdr.h`, `alive.h` | How is a command framed? What does alive carry? |
| `ath/ath10k/hw.h`, `core.c` | How are multiple images packed? |
| `ath/ath10k/bmi.h` | How does the bootloader load code? |
| `mediatek/mt76/mt76_connac_mcu.h` | What does an MCU message look like? |
| `broadcom/brcm80211/brcmfmac/firmware.h` | How does a FullMAC part pair firmware and NVRAM? |

::: notes
Give pairs twenty minutes and one row each, then share. The point is not to memorize formats but to internalize that the *driver headers are the specification* for the firmware interface. Everything in Modules 26 and 27 begins by reading these, because they are lawful, open, and more accurate than any third-party write-up.

Stress the method the walk reveals: every family has a container format, a boot handshake, and a command header, and the headers name all three. A new chip is not a new concept, only new field names. The reverse engineer's first move on any device is to find its driver in-tree and read exactly these files.

Lab L24 and L25 follow this slide: they build and parse synthetic versions of a TLV container and a devcoredump, so the formats become concrete without touching a vendor blob.
:::

## Common mistakes

- Treating a firmware file as a flat image and disassembling its container header
- Assuming the core family from the brand instead of confirming by decode fit
- Ignoring that calibration and board data are separate from the code
- Forgetting that the firmware owns packet-number counters across a restart
- Reading a devcoredump twice and finding it gone
- Believing offload made a bug disappear when it only moved behind the boundary

::: notes
Ask which of these the class has met. The container mistake is the most common first-day error in firmware reverse engineering and wastes the most time: you must carve a code section before any disassembly, and Module 27 opens on exactly that.

The packet-number mistake is the most dangerous in production. A firmware restart that resets a hardware CCMP counter under an unchanged key reuses a packet number and breaks confidentiality; it is a real bug class, not a hypothetical.

Labs L24 and L25 follow (30 minutes each). L24 parses a synthetic TLV/multi-image container and locates its sections and signature placeholder. L25 parses a synthetic devcoredump and recovers the last commands on the command ring before a simulated crash. Both generate their own blobs and read nothing from a vendor.
:::

## Summary and review questions

The firmware is a second computer: it owns the real-time MAC, loads from a typed container, and talks a command/event protocol the host can observe.

1. Why can the host not generate the ACK for a received data frame?
2. Name the three container styles and one driver for each.
3. How do you tell an iwlwifi command from a notification on the ring?
4. What two things does the alive notification hand the host that help a reverse engineer?
5. What does the host lose when firmware crashes and reloads, and why is the packet number special?
6. Why does moving a parser into firmware change its security significance?

::: notes
**Answers**

1. The ACK must start one SIFS (10 us) after the frame; a host bus round trip plus interrupt and softirq is far longer, so the on-chip MAC, sequenced by firmware, must do it.
2. TLV stream (iwlwifi, `iwl_ucode_tlv`); magic plus information elements (ath10k, `ath10k_fw_ie`, `QCA-ATH10K`); name-list firmware plus NVRAM text (brcmfmac).
3. The firmware sets bit 15 of the `sequence` field for an unsolicited message; responses carry the command's sequence.
4. The firmware version string (via the image) and, at runtime, SRAM addresses of the error and event logs (`error_event_table_ptr`, `log_event_table_ptr`) that anchor a disassembly.
5. In-flight frames, exact statistics, and hardware counters. The CCMP/GCMP transmit packet number must never go backward under the same key, or confidentiality breaks.
6. It leaves the host's visibility: less observable, patchable only by the vendor, and if pre-authentication, it becomes remote attack surface reachable by any device in range.
:::
