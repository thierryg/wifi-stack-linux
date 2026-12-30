# L03. Dissect a full association capture

**Goal.** Label every frame of a WPA3 association with its role and its sender, from the first beacon to the deauthentication.

**Duration.** 30 minutes. **Module.** 3.

## Needs

- `association.pcapng`, in this folder: 55 frames recorded on `mac80211_hwsim` (hostapd and wpa_supplicant 2.12.2, Linux 7.3.11)
- Wireshark to look at it, or the lab image, which contains tshark

The access point is `02:00:00:00:00:00` (AP) and the station `02:00:00:00:01:00` (STA). The capture was filtered: all beacons but two were removed.

## Steps

1. Open the capture and scroll through it once. Write down the phases you recognize.
2. Complete `start/label.py`. It prints `frame`, `role`, and `sender`, separated by tabs. Senders are `AP` and `STA`. The roles are:

   | Phase | Roles |
   |---|---|
   | Discovery | `beacon`, `probe-request`, `probe-response` |
   | Authentication | `sae-commit`, `sae-confirm` |
   | Association | `assoc-request`, `assoc-response` |
   | Keys | `eapol-1`, `eapol-2`, `eapol-3`, `eapol-4` |
   | Traffic | `data`, `action`, `ack`, `deauth` |

3. **The sender** is the station that put the frame on the air. An ACK has only a receiver address: deduce the sender. For a data frame, choose carefully between SA and TA.
4. **EAPOL messages.** Do not count frames: a retry would shift everything. Use the ACK and MIC bits of the key information field, and the key data length.
5. Run and check:

```sh
labs/common/lab-run.sh L03 start        # your version, then the check
labs/common/lab-run.sh L03              # the reference solution
labs/common/lab-run.sh L03 shell        # a shell in the VM, to explore
```

Results land in `build/labs/L03/`: `run.log` is the output of your script, `check.log` the verdict.

## Expected result

An extract of `build/labs/L03/labels.tsv`:

```text
6	sae-commit	STA
7	ack	AP
8	sae-commit	AP
[...]
18	eapol-1	AP
[...]
26	data	STA
27	ack	AP
28	data	AP
```

Frames 26 and 28 carry the same multicast packet. The station sends it to the AP (unicast on the air, acknowledged). The AP then repeats it for the whole cell (group addressed, not acknowledged). The source address is the station's in both.

## Cleanup

Delete `build/labs/L03` if you want.

## Going further

- Read the RSN element in the beacon (frame 1) and in message 2 (frame 20). The AP also repeats its own in message 3, encrypted. Which attack do these repetitions prevent?
- Which management frames have the Protected bit set? Why does the deauthentication have it, and what would the station do with one that does not?
- Record your own capture: see `record/run.sh`. Change `wpa3` to `wpa2` and compare the authentication frames.
