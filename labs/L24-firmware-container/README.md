# L24. Dissect firmware container files

**Goal.** Parse a firmware container as a stream of typed records (TLV), locate
its sections, and find the signature placeholder. You complete the defensive
TLV walker that refuses to read past the buffer.

**Duration.** 30 minutes.

**Needs.** The lab VM with `python3`. No hardware, no network, no vendor
firmware. The container is **synthetic** and generated at run time by `gen.py`.

## Legal and ethical frame

This lab never touches real vendor firmware. `gen.py` builds a small blob in a
documented, clearly-labelled synthetic TLV format. On your own machine you may
analyze firmware you are licensed to run on hardware you own (EU Directive
2009/24/EC Art. 6; US 17 U.S.C. 1201(f)/(j)); you never redistribute it. The
course works only on synthetic fixtures.

## Background

Module 25 showed that a firmware file is a container, not a flat image. The
iwlwifi style (`fw/file.h`: `struct iwl_ucode_tlv`) is a stream of records, each
a 32-bit type, a 32-bit length, then the value, padded to a 4-byte boundary.
ath10k (`hw.h`: `struct ath10k_fw_ie`) uses the same idea after a magic string,
and packs several code images in one file. This synthetic format mirrors both:
a magic, then VERSION, two CODE images, CALIBRATION, and a SIGNATURE record.

## Steps

1. Read `start/parse.py`. The walker is a stub that returns only the first
   record and ignores alignment.
2. Complete `walk()`:
   - loop over every record while a header still fits
   - read `type` and `length`, yield `(type, payload_offset, length)`
   - **refuse** a record whose value would run past the end of the buffer
   - advance by `length` rounded up to a 4-byte boundary
3. Run it:

   ```sh
   labs/common/lab-run.sh L24 start      # your version: should FAIL
   # edit start/parse.py until the five records print, then:
   labs/common/lab-run.sh L24            # the reference solution: PASS
   ```

## Expected result

`$OUT/records.tsv` lists all five records:

```
1	16	10	VERSION
2	36	512	CODE_A
3	556	300	CODE_B
4	864	64	CALIB
5	936	48	SIG
```

The check confirms five records, the version string `SYN-FW 1.0`, the signature
as the last record, and that the records cover the whole file with no gap.

## Cleanup

None. The VM is discarded after the run; `$OUT` lives only for the run.

## Going further

- Extend the format with an unknown type and confirm your walker skips it, the
  way real drivers skip unknown TLVs so new images load on old kernels.
- `strings -n 8 $OUT/fw.bin` finds the version string without any parsing, as it
  does on a real iwlwifi image.
