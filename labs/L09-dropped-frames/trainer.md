# L09 trainer notes

**Timing.** 5 minutes for the baseline and the filter, 10 to record and decode, 10 to explain the six reasons in `rx.c`.

## Answers

| Fault | Frame | Reason | Returned by |
|---|---|---|---|
| A | the same data frame, with the Retry bit and one sequence number | `RX_DROP_U_DUP` | `ieee80211_rx_h_check_dup()` |
| B | a data frame from a station that never associated | `RX_DROP_U_SPURIOUS_NOTIF` | `ieee80211_rx_h_check()` |
| C | a genuine encrypted frame, sent again under a new sequence number | `RX_DROP_U_REPLAY` | `ieee80211_crypto_ccmp_decrypt()` |
| D | a frame marked as protected, with a fresh packet number and random content | `RX_DROP_U_MIC_FAIL` | `ieee80211_crypto_ccmp_decrypt()` |
| E | a deauthentication without protection | `RX_DROP_U_UNPROT_UCAST_MGMT` | `ieee80211_drop_unencrypted_mgmt()` |
| F | clear text from an associated station | `RX_DROP_U_PORT_CONTROL` | `ieee80211_rx_h_data()` |

Points worth a discussion:

- **Fault A counts 4, not 5.** The first copy is not a duplicate. It goes further and fails like fault F, because it is not encrypted.
- **Fault B notifies the daemon.** `_NOTIF` means that `cfg80211_rx_spurious_frame()` found a listener: hostapd, which may answer with a deauthentication. Without a listener, the reason is `RX_DROP_U_SPURIOUS`.
- **Fault C and D differ by the packet number.** The replay check comes first and is cheap. The new sequence number gets the frame past the duplicate check.
- **Fault F has a misleading name.** `ieee80211_frame_allowed()` combines two tests: the station is not authorized, or the frame should have been encrypted. Both give `PORT_CONTROL`. Here the station is authorized, so it is the second one.

## The baseline

`0x10053` is `RX_DROP_U_UNHANDLED_MGMT`, about ten per second: one per beacon. `ieee80211_rx_h_mgmt()` returns it when the interface type does not process management frames in mac80211. On the station's radio, the P2P-Device interface created by wpa_supplicant accepts beacons, then finds no use for them.

## Usual failures

- **Only `0x10053` in the answers.** The baseline was not subtracted.
- **Empty trace.** Reasons are numbers in this tracepoint: a filter on a name matches nothing. Check the filter syntax with `trace-cmd start` in the foreground.
- **`provided file ... did not match any loaded modules`.** `-s` needs `vmlinux` as well. `--extra-symbols` loads the types without that match.
- **Counting entries in `drop.h`.** The list starts at `RX_DROP_U_MIC_FAIL` = 0x10001. The comments `0x10`, `0x20` in the file help.

## Going further

- **Station dump.** `rx drop misc` shows 25. Fault B is missing: there is no station entry to charge it to.
- **Alarm or not?** Duplicates are normal on a busy channel: an ACK was lost. A replay or a MIC failure is rare without an attack or a driver bug. Unprotected deauthentication frames deserve a counter in monitoring. wpa_supplicant and hostapd also receive an event for them.
- **bpftrace.** `tracepoint:skb:kfree_skb /args.reason >= 65536/ { @[args.reason] = count(); }`

The answers in `check.sh` are stored as digests, so that reading it does not spoil the lab. `start/` passes one criterion of eight: the station is still connected.
