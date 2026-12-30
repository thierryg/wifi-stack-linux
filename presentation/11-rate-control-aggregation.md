---
module: 11
title: Rate control and aggregation
part: III
minutes: 60
slides: 13
labs: -
kernel: 7.3
---

## Who chooses the rate, and on what evidence?

After this module you can:

- tell whether the host or the firmware selects the rate
- read the minstrel_ht statistics and explain a choice
- follow a Block Ack session from request to teardown
- use a fixed rate to diagnose, without drawing the wrong conclusion

::: notes
A transmitter never knows the state of the receiver. It knows what happened to the last frames, and it guesses. Every rate control algorithm is a loop: try, count acknowledgments, update an estimate, choose. The algorithms differ in the evidence they accept and in how much they spend on trying something new.

Aggregation belongs in the same module because the two decisions depend on each other. The overhead of a transmission is roughly constant, so the best rate depends on how many frames share that overhead. A high rate with single frames can be slower than a lower rate with long aggregates.

Definitions for the module: MCS is the modulation and coding scheme, NSS the number of spatial streams, GI the guard interval. An MPDU is one 802.11 frame, and an MSDU is the packet inside it.
:::

## Most current devices choose the rate in firmware

| Flag | Meaning | Drivers (7.3) |
|---|---|---|
| `HAS_RATE_CONTROL` | firmware or driver decides | `iwlwifi` mld, `ath10k` to `ath12k`, `mt7915`, `mt792x`, `mt7996`, `rtw88`, `rtw89` |
| not set | mac80211 runs minstrel_ht | `ath9k`, `mt7603`, `mt7615`, `mt76x0`, `mt76x2`, `brcmsmac` |

- The mac80211 algorithm covers CCK, OFDM, HT, and VHT, not HE or EHT
- A driver with Multi-Link Operation *must* set the flag

::: notes
Why did the decision move down? With 802.11ax, a transmission has more parameters: resource unit, guard interval, dual carrier modulation, multi-user groups. The scheduler that builds a multi-user transmission needs the rate at that moment. The host is too far away.

`minstrel_ht` has no rate groups for HE or EHT. A device that offers these modes must therefore bring its own algorithm. For multi-link devices, `ieee80211_register_hw()` refuses the registration if the flag is missing.

The consequence for diagnosis is important. With firmware rate control, the kernel shows you results (`iw station dump`: last TX rate, retries, failures) but no reasons. The reasons are in vendor debugfs files or firmware logs.

To find out which case applies, look for `HAS_RATE_CONTROL` in the debugfs file `hwflags` of the device, or for `rc_stats` in the directory of a station.
:::

## minstrel_ht groups rates, then compares throughput

| Element | Value |
|---|---|
| Group | same streams, guard interval, and bandwidth |
| Rates per group | up to 10 |
| Statistics update | every 50 ms (`HZ/20`) |
| Sampling | one probe every 20 ms (`HZ/50`) |
| Output | four best throughput rates, one most reliable rate |

::: notes
There are 42 groups: 16 for HT, 24 for VHT, one for CCK, and one for OFDM. The group structure matters because rates inside a group behave in an ordered way: if MCS 5 fails, MCS 7 will fail as well.

The names in the source are `max_tp_rate[]` and `max_prob_rate`. The first list answers "which rate moves the most data?" and the second "which rate will get through?". The second one is deliberately chosen with fewer streams when possible, because it serves as the last resort in a retry chain.

The probes follow a fixed sequence of types: *increase* tries rates slightly better than the current best, *jump* tries rates further up, and *slow* checks rates that are expected to be worse. A probe is sent as a single frame with one attempt, so that a failed probe costs little.

The debugfs file `rc_stats` of a station shows one line per rate, with letters marking the selected ones.
:::

## The feedback loop closes 20 times per second

![D26. The minstrel_ht feedback loop](../diagrams/D26-minstrel-feedback-loop.dot)

::: notes
Two clocks run in this loop. Counting happens for every TX status. The evaluation happens every 50 ms. Sampling has its own 20 ms interval. Everything runs in the context of transmission or status processing, without a timer: a station without traffic has no updates, so its statistics are old when traffic returns.

There is one shortcut. If the current best rate has more than 30 attempts and less than a quarter succeed, `minstrel_downgrade_rate()` reacts at once instead of waiting for the next update.

The quality of the loop depends on its input. A driver that reports only "the aggregate was sent" gives no usable evidence. It must report how many frames were sent and how many were acknowledged (`ampdu_len` and `ampdu_ack_len`), with the rates that were tried.

The algorithm cannot distinguish a collision from a weak signal. Both look like a missing acknowledgment. A busy channel therefore pulls the rate down, which uses more airtime and causes more collisions.
:::

## The estimate weighs success against duration

```c
/* net/mac80211/rc80211_minstrel_ht.c, minstrel_ht_get_tp_avg(), 7.3, abridged */
/* do not account throughput if success prob is below 10% */
if (prob_avg < MINSTREL_FRAC(10, 100))
	return 0;

nsecs = 1000 * overhead / ampdu_len;
nsecs += minstrel_mcs_groups[group].duration[rate] <<
	 minstrel_mcs_groups[group].shift;

if (prob_avg > MINSTREL_FRAC(90, 100))
	prob_avg = MINSTREL_FRAC(90, 100);

return MINSTREL_TRUNC(100 * ((prob_avg * 1000000) / nsecs));
```

::: notes
Read it as "probability divided by time". The time has two parts: the overhead, shared by all frames of an aggregate, and the duration of the frame itself.

The two limits are practical rules. Below 10%, the rate counts as useless. Above 90%, the probability is capped, because small differences there come from collisions and not from the rate. Without the cap, noise would make the choice jump between good rates.

Many texts say that minstrel uses an exponentially weighted moving average (EWMA) of the success probability. That is no longer true for this value. `minstrel_filter_avg_add()` is a second-order low-pass filter that follows a real change faster and suppresses noise better. A plain EWMA remains for the average aggregate length.

The function also explains a common observation: with short aggregates, the overhead dominates, and a more robust rate wins although a faster one works.
:::

## A retry chain falls from fast to safe

```c
/* include/net/mac80211.h, Linux 7.3 */
struct ieee80211_sta_rates {
	struct rcu_head rcu_head;
	struct {
		s8 idx;
		u8 count;
		u8 count_cts;
		u8 count_rts;
		u16 flags;
	} rate[IEEE80211_TX_RATE_TABLE_SIZE];
};
```

- Up to four entries: best throughput first, most reliable last
- `rate_control_set_rates()` publishes the table with RCU
- `struct rate_control_ops` is *in-kernel API*, for algorithms inside mac80211

::: notes
Hardware retries a frame without asking the host, because the answer must come within microseconds. The host therefore prepares the complete plan: rate, number of attempts, next rate, and so on. All the retry decisions are made before the first attempt.

A driver that sets `SUPPORTS_RC_TABLE` reads the station table and is told about changes through `.sta_rate_tbl_update`. Older drivers get the rates with each frame in `ieee80211_tx_info`. `ieee80211_get_tx_rates()` hides the difference.

`minstrel_ht` computes the number of attempts so that all attempts at one rate fit into about 6 ms. A rate with less than 20% success gets only two. The entries after the first one request RTS protection, on the assumption that a failure may be a hidden station.

The algorithm also limits the size of an A-MSDU for a weak link, through `max_rc_amsdu_len`. That is the first direct link between rate control and aggregation.
:::

## A-MPDU and A-MSDU save overhead in different ways

| | A-MSDU | A-MPDU |
|---|---|---|
| Joins | packets into one 802.11 frame | 802.11 frames into one transmission |
| Checksum, encryption | once for all | per frame |
| Loss of one part | everything is sent again | only that frame |
| Limit | 3839 or 7935 bytes (HT), up to 11454 (VHT and later) | 64 frames (HT, VHT), 256 (HE), 1024 (EHT) |
| Needs | capability of the receiver | Block Ack session |

::: notes
Combine both for the highest rates: several packets in each frame, many frames in each transmission. On a clean link, this is best. On a weak link, a large A-MSDU increases the size of the unit that can be lost.

mac80211 can build A-MSDUs in software. `ieee80211_amsdu_aggregate()` appends a packet to the last one in its flow, at enqueue time, if the hardware supports scattered buffers and the driver sets `TX_AMSDU`. It does not wait for more packets, so it adds no latency. Drivers with encapsulation offload do it in hardware.

A-MPDUs are always built by the driver or the device. mac80211 only negotiates the session.

::: security
The A-MSDU flag in the QoS header was not authenticated in the original design. One of the FragAttacks findings (CVE-2020-24588) uses this. Module 20 explains the fix and how to test for it.
:::
:::

## A Block Ack session is negotiated per station and TID

![D25. Transmit Block Ack session in mac80211](../diagrams/D25-block-ack-session.dot)

::: notes
Add Block Ack (ADDBA) and Delete Block Ack (DELBA) are action frames. The initiator proposes a TID, a buffer size, and a starting sequence number. The recipient answers with a status and the size it accepts.

The start needs two confirmations: from the driver that the hardware queue is ready, and from the peer. The state `OPERATIONAL` requires both, in any order. Until then, new frames wait in the `pending` list of the session. They are released afterwards, in order.

The diagram simplifies the code. In reality the state is a set of bits, such as `HT_AGG_STATE_DRV_READY` and `HT_AGG_STATE_RESPONSE_RECEIVED`.

Retries are limited. After three failures in a row, mac80211 waits 15 seconds between attempts. After 15 failures, it stops trying. A station that never aggregates may simply have exhausted this counter: `agg_status` in debugfs shows which sessions exist.

The requested buffer size stays at 64 for HT and VHT peers, because some old access points crashed when asked for less.
:::

## The driver answers one callback for all transitions

| `ampdu_action` | Driver's duty |
|---|---|
| `TX_START` | prepare the queue; return `TX_START_IMMEDIATE`, or 0 and call back later |
| `TX_OPERATIONAL` | start aggregating, with the accepted `buf_size` |
| `TX_STOP_CONT` | stop aggregating, send the rest as single frames |
| `TX_STOP_FLUSH` | station leaves: drop what is queued |
| `RX_START` | program the reorder window |
| `RX_STOP` | release it |

::: notes
The names are shortened: the constants start with `IEEE80211_AMPDU_`. The callback is `.ampdu_action` in `struct ieee80211_ops`, *in-kernel API*. It may sleep.

A driver that needs a firmware round trip returns 0 from `TX_START` and calls `ieee80211_start_tx_ba_cb_irqsafe()` when the firmware is ready. If it forgets the call, the session stays in its start state, frames collect in the pending list, and one TID stops while all others work. The stop side has the same trap with `ieee80211_stop_tx_ba_cb_irqsafe()`.

On the receive side, mac80211 keeps the reorder buffer unless the driver sets `SUPPORTS_REORDERING_BUFFER`. Devices with several receive queues reorder in the driver or in hardware, because the frames of one session may arrive on different CPUs.

If the firmware handles negotiation completely, the driver sets `TX_AMPDU_SETUP_IN_HW`, and mac80211 refuses to start a session.
:::

## Sounding and stream changes also move the rate

| Event | Path in Linux |
|---|---|
| Beamforming sounding | firmware only; mac80211 passes the capabilities |
| Spatial multiplexing power save (SMPS) frame | mac80211 updates `smps_mode` |
| VHT operating mode notification | `ieee80211_vht_handle_opmode()` |
| Result for the driver | `.link_sta_rc_update` with `RC_NSS_CHANGED`, `RC_BW_CHANGED` |

::: notes
Beamforming needs channel knowledge. The transmitter sends a sounding frame, the receiver returns a compressed description of the channel, and the transmitter computes its antenna weights. The exchange takes place within microseconds, in firmware. The host decides only whether to offer the feature: hostapd options such as `he_su_beamformer` and `eht_su_beamformer` set the capability bits.

A station may reduce its streams or its bandwidth at any time, usually to save power. mac80211 parses the notification, updates the station, and tells the rate control. User space sees `NL80211_CMD_STA_OPMODE_CHANGED`.

When a client suddenly falls to half its throughput with an excellent signal, check this path before the radio. Compare the NSS and the bandwidth in `iw station dump` before and after the change. Laptops do this when they switch to battery.

Module 13 covers the power save side of the same mechanism.
:::

## A fixed rate is a measuring tool, not a setting

```text
iw dev wlan0 set bitrates vht-mcs-5 2:7      # only two streams, MCS 7
iw dev wlan0 set bitrates                    # back to all rates
```

- `NL80211_CMD_SET_TX_BITRATE_MASK` (*stable UAPI*) limits the set of rates
- With `HAS_RATE_CONTROL`, the driver's `.set_bitrate_mask` decides what is honored
- `rc/fixed_rate_idx` in debugfs forces minstrel_ht (*debug only*)

::: notes
A fixed rate answers a precise question: does this rate work on this link? Sweep the MCS values, record the packet error rate at each one, and you have a curve of the radio without the influence of the algorithm. That is a good way to separate a radio problem from a rate control problem.

The method has traps. A mask that leaves no basic rate is refused with `-EINVAL`. The mask concerns the transmit direction of this device only. And a mask with one rate removes the safe end of the retry chain: a single fade then causes loss that adaptation would have avoided.

::: pitfall
Do not leave a mask in place after a test, and do not ship one to "stabilize" a link. The station that worked at MCS 7 in the lab is two rooms away at the customer's site. Verify that the mask took effect in the capture or in `iw station dump`, because a driver may ignore parts of it.
:::
:::

## Source walk and common mistakes

| Read | Question to answer |
|---|---|
| `rc80211_minstrel_ht.c`: `minstrel_ht_update_rates()` | What is the last entry of the chain? |
| `rate.c`: `rate_control_set_rates()` | How does the driver learn about it? |
| `agg-tx.c`: `ieee80211_tx_ba_session_handle_start()` | Who chooses the starting sequence number? |
| `agg-rx.c`: `__ieee80211_start_rx_ba_session()` | Which buffer size is offered? |

- Reading one "last TX rate" as the average rate
- Blaming rate control when aggregation is off
- Judging a rate by its number, not by its throughput

::: notes
All files are in `net/mac80211/`. Answers: the last entry is `max_prob_rate`. The driver learns about it through `.sta_rate_tbl_update` or at the next frame. mac80211 reads the next sequence number of the TID and passes it to the driver. The receive side offers the smallest of the peer's request, the driver's limit, and the limit of the 802.11 generation.

The first mistake is the most frequent. The kernel reports the rate of the last frame, and that may have been a management frame or a probe at a low rate. Take many samples, or use the expected throughput where the driver provides it.

The second mistake: at 1 Gb/s, an unaggregated 1500-byte packet takes about 12 µs on the air and roughly 100 µs of overhead. Without a Block Ack session, no rate can save the link. Check the session before you look at the MCS.
:::

## Summary and review questions

The best rate is the one with the most acknowledged data per microsecond, and it depends on the aggregate.

1. Why can minstrel_ht not drive an 802.11ax device?
2. Why is success probability capped at 90%?
3. What two confirmations does a transmit Block Ack session need?
4. One TID stops, others work. Which callback do you check?
5. When is a smaller A-MSDU faster?
6. Why is a fixed rate dangerous in production?

::: notes
**Answers**

1. It has no HE or EHT rate groups, and the host is too far from the multi-user scheduler.
2. Small differences near 100% come from collisions. The cap avoids useless changes.
3. The driver's readiness and the peer's positive ADDBA Response.
4. The start or stop callback for the session: `ieee80211_start_tx_ba_cb_irqsafe()` or its stop counterpart. Frames wait in the pending list until it is called.
5. On a link with frame errors, because the whole A-MSDU is sent again after an error.
6. It removes adaptation and the reliable last entry of the retry chain.

For discussion: you receive a capture in which a client alternates between MCS 9 and MCS 2 every few seconds. List three causes, and the evidence that separates them. Good answers mention interference, power save with stream changes, and roaming decisions of a second radio that shares the antenna.
:::
