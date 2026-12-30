# L27. Capture a live firmware interface

**Goal.** Decode a capture of the host/firmware interface into labelled messages.
On hardware you own, capture your own USB adapter with usbmon; in the VM, decode
the shipped synthetic fallback.

**Duration.** 30 minutes.

**Needs.** The lab VM with `python3`. **HW (optional):** a USB Wi-Fi adapter you
own, for the live capture. The check runs on the synthetic fallback, so no
hardware is required to pass.

## Legal and ethical frame

Capture only traffic to and from **your own** device: filter usbmon by bus and
device address so you never record another device. The shipped
`sample-usbmon.txt` is a clearly-labelled synthetic fixture, not real traffic.
Basis: EU 2009/24/EC Art. 6; US 1201(f)/(j). Never redistribute firmware.

## Background

Module 26: usbmon records every URB to and from a USB device, so for a dongle it
shows the exact bytes crossing the boundary. Bulk OUT carries commands, bulk IN
carries events and frames. You apply the header layout from L26 (opcode, group,
sequence; bit 15 marks an unsolicited event) to the captured bytes.

## Steps (hardware, optional)

On a machine with your own USB adapter:

```sh
sudo modprobe usbmon
# find your device's bus/addr with lsusb, then capture just it, e.g. in
# Wireshark on the usbmonN interface, or the debugfs text interface.
# Save the decoded text as $OUT/usbmon.txt to have run.sh use it.
```

## Steps (VM, always)

1. Read `start/decode.py`. `decode_line()` leaves direction and fields unset.
2. Complete it: find the endpoint token (`Bo`/`Bi`), set direction, convert the
   hex after `=` to bytes, parse `opcode`, `group`, `seq`, and `kind`.
3. Run:

   ```sh
   labs/common/lab-run.sh L27 start      # your version: should FAIL
   labs/common/lab-run.sh L27            # the reference solution: PASS
   ```

## Expected result

`$OUT/decoded.tsv`:

```
0	OUT	0x04	0x01	0x0001	command
1	IN	0x04	0x01	0x8001	event
2	OUT	0x0A	0x01	0x0003	command
3	IN	0x12	0x01	0x8000	event
```

Two commands (bulk OUT), two events (bulk IN); the notification `0x12` is
detected by its sequence bit 15.

## Cleanup

`sudo modprobe -r usbmon` if you loaded it. The VM is discarded after the run.

## Going further

- Capture a scan on your own adapter and find the command that triggers it.
- Feed the real capture through your L26 dissector to label the payloads too.
