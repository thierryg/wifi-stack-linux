# Wi-Fi firmware analysis toolkit

Runnable scripts for the workflow taught in Modules 25-27: recover the code and
content of a Wi-Fi firmware image, understand it, and audit it.

## Legal and ethical scope

Use these tools **only** on firmware for hardware **you own or are authorized to
assess**, for interoperability, maintenance, and security research. The legal
basis is EU Directive 2009/24/EC (decompilation for interoperability) and, in
the US, the DMCA §1201 exemptions for security research and interoperability.

- **Never redistribute** a vendor firmware blob. These scripts read a local
  file and write analysis *about* it; they do not copy the firmware anywhere you
  would share.
- The goal is an **audit**: locate a bug class and its fix, then report it
  through the vendor's coordinated-disclosure process. None of these scripts
  produces an exploit or bypasses signature verification.
- Treat every firmware file as **untrusted input**. The parsers use the Python
  standard library, take the path as an argument, and never import code from the
  directory that holds the blob. Run them with `python3 -I`.

## The pipeline

| Step | Script | What it does | Needs |
|---|---|---|---|
| 1. Acquire | `fw-acquire.sh PATH` | Copy a firmware for analysis, record provenance: hashes, `ethtool -i`, the dmesg load lines, on-disk vs loaded | root for the device parts |
| 2. Carve | `fw-carve.py FILE` | Entropy scan, then split the container into sections with offsets, sizes, and load addresses | `binwalk` optional |
| 3. Identify | `fw-archid.py FILE` | Guess the CPU architecture and endianness | `capstone` optional |
| 4. Forensic | `fw-devcoredump.py DUMP` | Split a crash snapshot into regions, carve strings, find the command ring | — |
| 5. Static | `fw-ghidra-load.sh SECTION BASE` | Import a carved section into Ghidra at its base address and export functions | Ghidra |
| 6. Dynamic | `fw-emulate.py SECTION BASE ADDR` | Run one handler under Unicorn with a crafted input and dump state | `unicorn` |

A typical session:

```sh
sudo tools/firmware-re/fw-acquire.sh /lib/firmware/ath10k/QCA6174/hw3.0/firmware-6.bin wlan0 work/
tools/firmware-re/fw-carve.py --profile ath10k work/firmware-6.bin -o work/sections
tools/firmware-re/fw-archid.py work/sections/*-code.bin
tools/firmware-re/fw-ghidra-load.sh work/sections/0001-code.bin 0x00900000 -o work/ghidra
tools/firmware-re/fw-emulate.py work/sections/0001-code.bin 0x00900000 0x009012a0 --input work/cmd.bin
```

## Where the ground truth is

A firmware has no symbols; the **in-tree driver** is your symbol table.

| Driver | File with the container format and command enums |
|---|---|
| iwlwifi | `drivers/net/wireless/intel/iwlwifi/fw/file.h`, `fw/api/*.h` |
| ath10k/11k/12k | `drivers/net/wireless/ath/ath1?k/{hw,wmi}.h`, `core.c` |
| mt76 | `drivers/net/wireless/mediatek/mt76/*/mcu.{c,h}` |
| brcmfmac | `drivers/net/wireless/broadcom/brcm80211/brcmfmac/` |

Read the format there first; carve second. The scripts carry a few known
profiles, but the header file is always right.

## Important limits

- If the on-disk blob is **encrypted or signed**, you will not get plaintext
  from the file. Get it from **runtime**: `fw-devcoredump.py` on a crash
  snapshot, which contains firmware SRAM after the boot ROM decrypted it.
- The on-flash image is often only a **patch**; the bulk sits in on-die ROM you
  cannot read from disk. `fw-carve.py` flags when a section looks like a patch.
