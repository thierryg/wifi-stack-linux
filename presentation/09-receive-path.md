---
module: 9
title: Receive path
part: II
minutes: 75
slides: 17
labs: L09
kernel: 7.3
---

## How does a received signal become a trusted Ethernet frame?

After this module you can:

- follow a frame from the DMA ring to the IP stack
- say which check rejects a duplicate, a replay, or a clear-text frame
- explain a latency peak at 100 ms
- name the reason for a dropped frame, from a tracepoint

::: notes
Transmission is about scheduling. Reception is about trust. Everything that arrives was sent by an unknown transmitter, and could be damaged, repeated, reordered, or hostile. At the end of the path, an Ethernet frame comes out that the IP stack will believe.

Two kinds of problems bring people to this code. The first is a frame that is visible in a capture, but never reaches the application: it was dropped, and the question is where. The second is latency, which often comes from the reorder buffer.

Most of the module is one file, `net/mac80211/rx.c`. Drivers with offloads bypass a large part of it, and we will see which checks they then have to do themselves.
:::

## The driver polls a ring and describes each frame

1. The device writes frames to memory, then raises an interrupt
2. The handler masks the interrupt and schedules **NAPI** (kernel polling for network devices)
3. The poll function processes frames up to a budget
4. For each: fill `struct ieee80211_rx_status` from the hardware descriptor, and call mac80211
5. Ring empty: enable the interrupt again

::: embedded
USB and SDIO devices have no ring visible to the host. Their drivers receive from a completion handler or a thread, with more delay per frame.
:::

::: notes
An example to read is `mt76_dma_rx_poll()` in `drivers/net/wireless/mediatek/mt76/dma.c`. It loops on `mt76_dma_rx_process()` until the budget is used, and then hands the frames to mac80211 in `mt76_rx_poll_complete()`.

Under load, interrupts stay off and polling continues. At low load, each frame costs an interrupt. This is why processor load does not grow linearly with throughput.

A device may have several rings, one per processor, a mechanism called RSS, *receive side scaling*. The driver then sets `USES_RSS`, and frames from one station arrive in parallel on several processors. Station statistics must then be kept per processor, and such devices normally handle reordering in the hardware or the driver.

If the ring overflows, the device drops frames silently. Only a driver counter shows it: `ethtool -S wlan0`, or debugfs.
:::

## The status travels in the control buffer

`struct ieee80211_rx_status`, in `skb->cb`:

| Field | Content |
|---|---|
| `freq`, `band`, `bw`, `encoding`, `rate_idx`, `nss` | channel and rate |
| `signal`, `chain_signal[]` | dBm, total and per antenna |
| `link_id`, `link_valid` | which link of a multi-link connection |
| `flag`: `DECRYPTED`, `IV_STRIPPED`, `MIC_STRIPPED` | what the hardware removed |
| `flag`: `PN_VALIDATED`, `DUP_VALIDATED` | checks already done |
| `flag`: `FAILED_FCS_CRC`, `8023` | damaged, or already Ethernet |

::: notes
The flags have the prefix `RX_FLAG_`. They are a contract: each flag makes mac80211 skip a step. A driver that sets `RX_FLAG_DECRYPTED` claims that the integrity code was verified. If the firmware reports success for a frame that it did not check, forged frames enter the system, and no other layer will notice.

`RX_FLAG_PN_VALIDATED` claims more: the packet number was checked, so replays are excluded. Many vulnerabilities in drivers are errors in the translation from a hardware descriptor to these flags.

The size matters. The structure must fit into the 48 bytes of `skb->cb`, and this is checked at build time. That is why the fields are packed so tightly.

The signal is optional. A driver without a value sets `RX_FLAG_NO_SIGNAL_VAL`. The simulated radio always reports the same signal, so lab results on signal mean nothing.
:::

## The context decides the entry point

| Function | Context | Delivery |
|---|---|---|
| `ieee80211_rx_list()` | softirq, RCU read lock | into the caller's list |
| `ieee80211_rx_napi()` | softirq | list, then GRO |
| `ieee80211_rx_ni()` | process | disables softirqs itself |
| `ieee80211_rx_irqsafe()` | any, also hard interrupt | queue, then a tasklet |

::: pitfall
Do not mix these functions in one driver, and do not run them concurrently with the TX status functions. Frames would be reordered, or data corrupted, without any warning.
:::

::: notes
All four end in `ieee80211_rx_list()`. Modern PCIe drivers use `ieee80211_rx_napi()`, or call `ieee80211_rx_list()` for a batch and deliver it themselves, as mt76 does.

`ieee80211_rx_irqsafe()` is the easiest to call correctly, and the slowest: the frame waits in a queue until a tasklet runs. Simple USB drivers and the simulator use it.

The kernel documentation contains the rule about mixing. `ieee80211_rx_irqsafe()` is only compatible with `ieee80211_tx_status_irqsafe()`.

The function first refuses frames in some global states: during suspend, during a hardware restart, or before the device is started. It also validates the rate, since an invalid index would later read outside an array. The warnings of the form "Rate marked as an HE rate but data is invalid" show a bug of the driver, not a bad frame from the air.
:::

## A frame passes a fast path or a chain of checks

![D21. mac80211 receive path](../diagrams/D21-receive-path.dot)

::: notes
Three routes lead to the network stack.

*Decapsulated by hardware.* The frame arrives with an Ethernet header, and mac80211 only updates statistics and delivers it.

*Fast path.* The frame is still an 802.11 frame, but the hardware did the difficult checks. One function converts and delivers it.

*Slow path.* All checks in software, one handler after the other. Management frames always go this way, and so does data on simple hardware.

Between the entry and these routes, `__ieee80211_rx_handle_packet()` finds the station from the transmitter address, or from the pointer that the driver supplied, and the interface from the station. A frame that belongs to no station may go to several interfaces, each of which receives a copy: beacons are the usual case.

All of this runs under `rcu_read_lock()`. No wiphy mutex, no RTNL.
:::

## Monitor interfaces get their copy first

- `ieee80211_rx_monitor()` runs **before** any check
- It builds the radiotap header from `ieee80211_rx_status`
- Damaged frames: monitors only, and only if the hardware passes them
- Frames shorter than 16 bytes, and most control frames, stop here

::: pitfall
A frame in Wireshark proves that the driver delivered it. It does not prove that mac80211 accepted it.
:::

::: notes
This position explains a common puzzle: the capture on the receiver shows the frame, with an ACK, and the application does not see it. The monitor copy comes from before the duplicate check, the decryption, and the replay check.

The ACK does not prove acceptance either. The hardware acknowledges a frame if the address and the checksum are correct, within a few microseconds, long before software looks at the content.

Without a monitor interface, the function only removes the checksum and vendor headers. With one, each frame is copied and gets a radiotap header, which costs memory bandwidth. Measuring throughput while capturing on the same device gives low results.

Two flags let the driver control the copies: `RX_FLAG_ONLY_MONITOR` and `RX_FLAG_SKIP_MONITOR`.

Module 21 covers what a capture can and cannot show.
:::

## Handlers run in order, and the first refusal wins

| Handler `ieee80211_rx_h_...` | Refuses |
|---|---|
| `check_dup` | retransmission of the last frame |
| `check` | data from a station that is not associated |
| *(reorder buffer)* | frames older than the window |
| `decrypt` | bad integrity code, replay, no key |
| `defragment` | fragments with different keys, or a gap |
| `amsdu`, `data` | invalid headers, closed port, clear text |
| `mgmt_check`, `action` | unprotected management frames |

::: notes
Each handler returns `RX_CONTINUE`, `RX_QUEUED`, or a reason for the drop. The macro `CALL_RXH` stops at the first result other than `RX_CONTINUE`.

The chain has two parts. The checks before the reorder buffer run at once, in `ieee80211_invoke_rx_handlers()`. The others run when the buffer releases the frame, in `ieee80211_rx_handlers()`, with the spinlock `rx_path_lock` held. The lock is necessary because a release can come from two places: the arrival of a frame, and the timer.

The order is a matter of security. Decryption comes after reordering, because the packet number must increase, and it only does so in the original order. Aggregated frames are split after the integrity check, never before.

`check_dup` compares only with the last sequence number of the same traffic identifier (TID), and only for frames with the Retry bit. A real replay is found later, by the packet number.
:::

## Encryption is verified three times, for three questions

- **Is it authentic?** MIC: `RX_DROP_U_MIC_FAIL`
- **Is it new?** Packet number: `RX_DROP_U_REPLAY`
- **Should it have been encrypted?** Clear text while a key exists: `RX_DROP_U_PORT_CONTROL` for data, `RX_DROP_U_UNPROT_UCAST_MGMT` for management

::: security
The last question is the one that implementations forget. EAPOL is the only data accepted in clear text once a key exists, and only if it is addressed to us or to the 802.1X group address.
:::

::: notes
`ieee80211_rx_h_decrypt()` chooses the key: a pairwise key for unicast frames, a group key for multicast, the IGTK for protected multicast management frames, and the BIGTK for beacons. For a clear-text frame, it also searches a key, but only to remember that one exists. The refusal comes later, in `ieee80211_frame_allowed()` for data and in `ieee80211_drop_unencrypted_mgmt()` for management frames.

`ieee80211_frame_allowed()` is short, and it is the 802.1X port: data needs an authorized station, and EAPOL is the exception. The name `RX_DROP_U_PORT_CONTROL` covers both cases, "port closed" and "clear text", which can mislead.

Unprotected deauthentication frames also generate an event, `NL80211_CMD_UNPROT_DEAUTHENTICATE`. The daemon uses it to start an SA Query, and a monitoring system can use it to detect an attack (Module 20).

Fragments have their own checks. All fragments must have the same key color and consecutive packet numbers. These are the corrections for FragAttacks from 2021.
:::

## Each traffic class has its own replay counter

```c
/* net/mac80211/wpa.c, ieee80211_crypto_ccmp_decrypt(), Linux 7.3, abridged */
queue = rx->security_idx;
res = memcmp(pn, key->u.ccmp.rx_pn[queue], IEEE80211_CCMP_PN_LEN);
if (res < 0 ||
    (!res && !(status->flag & RX_FLAG_ALLOW_SAME_PN))) {
	key->u.ccmp.replays++;
	return RX_DROP_U_REPLAY;
}
/* ... verify the MIC, unless the hardware did ... */
memcpy(key->u.ccmp.rx_pn[queue], pn, IEEE80211_CCMP_PN_LEN);
```

- 17 counters per key: 16 for the TIDs, 1 for management frames
- The counter is updated only **after** the MIC is verified

::: notes
The transmitter increments a 48-bit packet number for each frame. The receiver accepts only values greater than the last one.

Why one counter for each TID? Priorities change the order of transmission. A voice frame with number 1001 may leave before a background frame with number 1000. With a single counter, the second would look like a replay.

The last line matters: if the counter were updated before the verification, one forged frame with a huge number would block all later frames. This would be a denial of service with a single packet.

`RX_FLAG_ALLOW_SAME_PN` exists for hardware that splits an A-MSDU into several frames: all of them carry the same number.

The number of replays is visible in debugfs, in the file `replays` of each key. A slow increase in normal use may come from a driver that delivers frames in the wrong order. A fast increase deserves a capture.
:::

## Fast RX trusts the hardware, if it did the work

`ieee80211_check_fast_rx()` prepares `sta->fast_rx` when:

- the station is authorized, and the cipher is CCMP, GCMP, or none
- the hardware reorders by itself, or there is no aggregation
- access point: the hardware tracks power save (`AP_LINK_PS`)

Then, for each frame: `DUP_VALIDATED`, `DECRYPTED`, and `PN_VALIDATED` must be set, unicast, no fragment, not EAPOL

::: notes
The idea is the same as `fast_tx` in Module 8. Everything that does not change between frames is computed once, when the station becomes authorized or when the key changes. For each frame, one function checks a few bits, moves the addresses, and delivers.

If one condition fails, the function returns `false`, and the frame takes the slow path. Nothing is lost except time. There is a comment in the code, "after this point, don't punt to the slowpath!": from there, the frame was modified, and any problem means a drop.

*802.3 decapsulation offload* goes further: the hardware delivers Ethernet frames, with the flag `RX_FLAG_8023`. mac80211 enables it for each station with `.sta_set_decap_offload`, under the same conditions as fast RX.

To find out which path is used, count calls to `ieee80211_rx_handlers` with bpftrace. If the counter follows the number of data packets, the fast path is not active. The compiler may inline any static function, so check that the name exists in `/proc/kallsyms` before you trust a count of zero.
:::

## The reorder buffer turns loss into delay

![D22. Reorder buffer: a gap filled, then a gap that times out](../diagrams/D22-reorder-buffer.mmd)

::: notes
With a Block Ack agreement, the transmitter sends up to 1024 frames without waiting. If one is lost, only this one is repeated, and it arrives after its successors. TCP suffers from disorder, and the replay check requires order, so the receiver waits.

`struct tid_ampdu_rx` holds the state for one station and one TID: `head_seq_num`, the next expected number, and `reorder[]`, one place for each number of the window. The maximum size is 64 for HT and VHT, 256 for HE, 1024 for EHT, and the driver may reduce it.

A frame beyond the window moves the window, and releases everything before it. A frame older than the head is freed.

*Head-of-line latency.* If the transmitter gives up on frame 104, nobody tells the receiver. Frame 105 waits until the timer expires: `HT_RX_REORDER_BUF_TIMEOUT` is `HZ / 10`, 100 milliseconds. A latency histogram with a peak at 100 milliseconds points here. A Block Ack Request, or the next 64 frames, would release it sooner, which is why the effect hurts sparse traffic, such as voice and games.
:::

## Every refusal has a name

```c
/* net/mac80211/drop.h, Linux 7.3, abridged */
#define MAC80211_DROP_REASONS_UNUSABLE(R)   \
    /* 0x00 == ___RX_DROP_UNUSABLE */       \
    R(RX_DROP_U_MIC_FAIL)                   \
    R(RX_DROP_U_REPLAY)                     \
    R(RX_DROP_U_BAD_MMIE)                   \
    R(RX_DROP_U_DUP)                        \
    R(RX_DROP_U_SPURIOUS)                   \
```

- About 90 reasons; mac80211 is subsystem 1: `REPLAY` is `0x10002`
- `ieee80211_rx_handlers_result()` calls `kfree_skb_reason()` with it

::: older
Before 6.4, there were two results, "unusable" and "monitor", and a silent free. 6.1 has only counters.
:::

::: notes
The kernel has a common system of drop reasons, `enum skb_drop_reason`. The upper 16 bits are the subsystem, the lower 16 bits the reason. mac80211 registers its table of names at load time with `drop_reasons_register_subsys()`.

The numbers are *debug only*: a new reason in the middle of the list changes those that follow. Always translate a number with the table of the running kernel.

From 6.4 to 6.14, there was a second group for frames that were given to "cooked" monitor interfaces. It disappeared in 6.15, together with that kind of interface.

In 6.1, the receive handlers use `dev_kfree_skb()`, which is another name for `consume_skb()`. The tracepoint `kfree_skb` therefore shows nothing. On such a kernel, use the counters of the station, the debugfs statistics, and bpftrace on the return value of the handlers.
:::

## Two tools show the reason

```text
# trace-cmd start -e skb:kfree_skb -f 'reason >= 65536'
# trace-cmd show          (a replayed frame was injected, Linux 7.3 lab)
<idle>-0  [000] b.s2.  113.797039: kfree_skb: [...] protocol=54528
  location=ieee80211_rx_handlers+0xb8a/0xba70 [mac80211] reason: 0x10002
```

| Tool | Gives | Limit |
|---|---|---|
| tracepoint `skb:kfree_skb` | number, function, process | mac80211 reasons are not translated |
| drop monitor (`dropwatch`) | name, frame content | needs `CONFIG_NET_DROP_MONITOR` |

::: pitfall
Drops in the reorder buffer and in the fast path use `dev_kfree_skb()`: no event at all.
:::

::: notes
The filter keeps only reasons that belong to a subsystem. Without it, every normal rejection in the IP stack appears as well. The tracepoint knows the names of the core reasons only, hence the raw number. `0x10002` is subsystem 1, reason 2: `RX_DROP_U_REPLAY`.

Expect background noise. In the lab, the most frequent reason by far was `0x10053`, `RX_DROP_U_UNHANDLED_MGMT`: beacons that no one needed. Exclude it before you count.

The drop monitor is a netlink interface of the kernel, with `dropwatch` as its client. In packet mode, it sends the reason as text, because it looks up the table of the subsystem. We checked this in the source, and did not run it in the lab.

Counters complete the picture: "rx drop misc" and "rx duplicate" in `iw dev wlan0 station dump`, and `replays` for each key in `/sys/kernel/debug/ieee80211/phy0/keys/`. After five injected replays, that file contained 5.

::: older
In 6.1, no drop of the receive handlers appears in `kfree_skb`. Use the counters.
:::
:::

## Delivery: order, port, and bridge

- `napi_gro_receive()` merges consecutive TCP segments, if the driver uses NAPI
- EAPOL goes to the daemon: over nl80211 if it asked for it, otherwise through a packet socket
- Access point: a frame for another client goes **back to the air**, without the bridge or netfilter
- 4-address frames: only on interfaces configured for it, needed to bridge a client

::: security
`ap_isolate=1` stops the internal forwarding. The frame then goes to the network stack, where a bridge may still return it: check the whole path.
:::

::: notes
`ieee80211_deliver_skb()` contains the internal forwarding. If the destination is a station of the same interface, the frame is transmitted directly. The firewall of the access point does not see it. This surprises people who write nftables rules between Wi-Fi clients. The flag that disables it is `IEEE80211_SDATA_DONT_BRIDGE_PACKETS`, set by hostapd.

Multicast is copied: once for the local stack, once for the air. The original sender receives its own frame, and must ignore it.

An EAPOL frame sent to the 802.1X group address gets a new destination address, that of the interface. The comment explains the reason: a bridge would otherwise forward it to the wired network, before the client is authorized.

With three addresses, a client can only send frames with its own address as the source, so bridging virtual machines behind a client fails. The fourth address solves it, if the access point agrees. An unexpected 4-address frame gives `RX_DROP_U_UNEXPECTED_4ADDR` and an event for hostapd.
:::

## Source walk: rx.c, agg-rx.c, drop.h

| Read | Question to answer |
|---|---|
| `ieee80211_rx_list()` | In which states are all frames refused? |
| `ieee80211_invoke_fast_rx()` | From where on is the slow path impossible? |
| `ieee80211_rx_h_check()` | Why is EAPOL accepted before ASSOC? |
| `ieee80211_sta_manage_reorder_buf()` | Which two cases free the frame? |
| `ieee80211_sta_reorder_release()` | When is a gap abandoned? |
| `__ieee80211_start_rx_ba_session()` | What limits the window? |
| `ieee80211_frame_allowed()` | Which frame passes a closed port? |

::: notes
Allow twenty minutes.

Suggested answers for the trainer. Frames are refused while suspending or suspended, during a restart, and before the start. In the fast path, the comment "after this point, don't punt to the slowpath!" marks the limit. EAPOL is accepted before ASSOC because the first handshake message may arrive before the kernel has finished processing the association response. The reorder buffer frees frames older than the head, and frames whose place is already taken. A gap is abandoned when a later frame has waited more than `HZ / 10`. The window is limited by the request, by the generation of the peer, and by `max_rx_aggregation_subframes`. EAPOL passes the closed port, if it is addressed to the interface or to the group address.

Compare `ieee80211_rx_handlers_result()` in 6.1 and in 7.3 if two trees are available: it is the best summary of what drop reasons improved.
:::

## Common mistakes

- Concluding from a capture that the kernel accepted the frame
- Setting `RX_FLAG_DECRYPTED` when the hardware reported an error
- Mixing the entry points, or calling them from two contexts
- Looking for a network problem when the peak is at 100 ms
- Trusting the absence of `kfree_skb` events
- Hard-coding drop reason numbers in a script

::: notes
The second one is a security hole, not a performance problem. In a review of a driver, find the function that fills `ieee80211_rx_status`, and check each path on which the hardware reports an integrity error. The frame must be dropped, or marked as damaged.

Lab L09 follows (25 minutes). A script injects six kinds of faulty frames into a simulated network: a repeated frame, data from an unknown station, a replayed frame, a payload that nobody encrypted, a deauthentication without protection, and clear text from an associated station. Participants trace `skb:kfree_skb`, find the drop reason for each fault, and translate the number. The connection must survive all of them.

The script refuses to run on real radios. Ask participants to predict the reason before each test: the table of handlers earlier in this module is enough to do so.
:::

## Summary and review questions

A received frame is refused by default. It must be new, in order, authentic, and allowed, and each refusal has a name.

1. Why does a frame appear in a capture and not in the application?
2. Why does decryption come after reordering?
3. Why is there one replay counter for each TID?
4. What causes a delay of about 100 ms?
5. Which flags must a driver set for fast RX with encryption?
6. A drop does not appear in `kfree_skb`. Where can it have happened?
7. Which data frame may pass in clear text after the key is installed?

::: notes
**Answers**

1. The monitor copy is made before all checks. The frame may be a duplicate, a replay, or fail decryption.
2. The packet number must increase from frame to frame, which is true only in the original order.
3. Priorities let frames overtake each other. With one counter, a delayed frame would look like a replay.
4. A gap in the reorder buffer that is never filled. The timer releases the frames after `HZ / 10`.
5. `RX_FLAG_DUP_VALIDATED`, `RX_FLAG_DECRYPTED`, and `RX_FLAG_PN_VALIDATED`.
6. In the hardware or the driver, in the reorder buffer, or in the fast path, which free frames without a reason.
7. EAPOL, addressed to the interface or to the 802.1X group address.
:::
