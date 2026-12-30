---
module: 10
title: QoS, queues, and airtime
part: III
minutes: 75
slides: 17
labs: L10
kernel: 7.3
---

## Why does one slow station hurt everyone, and how does Linux prevent it?

After this module you can:

- follow a packet from its DSCP value to a hardware queue
- name each queue on the transmit path and the limit that bounds it
- explain the airtime scheduler and Airtime Queue Limits (AQL)
- choose a tuning knob, and know whether it is stable

::: notes
Two different problems hide behind "the Wi-Fi is slow". The first is *sharing*: a station with a poor signal occupies the medium for a long time, and every other station waits. The second is *queuing*: packets sit in a buffer that is larger than the link needs, so latency grows although throughput looks fine.

Linux solves both in mac80211, but only when the driver cooperates. The driver must pull frames from the intermediate queues, report the airtime it used, and, for AQL, accept that the host limits what it hands over.

Quality of service (QoS) is a third subject that people mix with the first two. A priority decides who goes first. It creates no capacity and it does not shorten a queue. Keep the three questions apart during the module: who goes first, who gets how much, and how much waits.
:::

## Equal packets means unequal airtime

![I08. Modeled throughput of two stations, packet-fair and airtime-fair](../illustrations/I08-airtime-fairness.svg)

::: notes
These numbers come from a model, not from a measurement. One access point sends to two saturated stations, without loss. A transmission of *n* frames at rate *r* takes 100 µs of overhead plus *n* × 1540 bytes / *r*. The fast station runs at 866.7 Mb/s, the slow one at 6.5 Mb/s.

In the packet-fair case, a shared first-in, first-out queue holds as many packets for each station. The slow station can fit two frames into the maximum duration of a transmission, so the fast one also gets two per round. Both reach 5.97 Mb/s, and the slow station owns 97% of the airtime. This is the *802.11 rate anomaly*.

In the airtime-fair case, both own half of the time. The slow station falls to 3.08 Mb/s, the fast one reaches 380 Mb/s. Fairness in time therefore has a loser, and the slow station can feel it.

Change the overhead or the aggregate size and the values move. The shape does not.
:::

## A packet can wait in four places, and each has its own limit

![D23. Queuing stages on the transmit path and the limit that applies to each](../diagrams/D23-queuing-stages.dot)

::: notes
Latency is the sum of all these queues, so a limit on one of them only moves the problem to the next. The design rule is to keep packets as high as possible in this chain. High up, they are still sorted by station and flow, and CoDel can still drop or mark them. Below the dequeue call, they are committed: encrypted, numbered, and in order.

The first stage is easy to forget. TCP limits how much data a socket may hold below it (*TCP small queues*). Wi-Fi needs more than Ethernet to build aggregates, so mac80211 sets `sk_pacing_shift` to 7 instead of the default 10. The limit grows from about 1 ms to about 8 ms of data at the pacing rate.

The double arrow carries the feedback that makes the system work. Without a TX status, the host cannot know how much is still pending below.
:::

## Classification turns a DSCP value into an access category

| DSCP (examples) | User priority | Access category |
|---|---|---|
| EF, VA | 6 | AC_VO |
| CS6, CS7 | 7 | AC_VO |
| AF4x, CS4, CS5 | 4, 4, 5 | AC_VI |
| AF3x, CS3 | 4 | AC_VI |
| AF2x | 3 | AC_BE |
| Default, AF1x, CS2 | 0 | AC_BE |
| CS1 | 1 | AC_BK |

::: notes
`cfg80211_classify8021d()` maps the Differentiated Services Code Point (DSCP) to a user priority (UP) from 0 to 7. `ieee80211_select_queue()` then maps the priority to an access category (AC). For data frames, the priority is also the traffic identifier (TID).

The base rule takes the top three bits of the DSCP. Exceptions follow RFC 8325, because the plain rule would send EF voice packets (46) to priority 5, which is video.

The IP header is not always consulted. An `skb->priority` between 256 and 263 sets the priority directly, and a nonzero VLAN priority comes before the DSCP. EAPOL frames always get priority 7. A peer without QoS support always gets best effort.

::: security
CS6 and CS7 reach the voice category. RFC 8325 recommends mapping them to priority 0 when only client devices sit behind the access point: a flood of CS6 packets would otherwise starve the cell. Remark at the edge or set a QoS Map.
:::
:::

## A QoS Map replaces the default table

```text
# hostapd.conf: exceptions first, then a DSCP range for each priority 0 to 7
qos_map_set=53,2,22,6,8,15,0,7,255,255,16,31,32,39,255,255,40,47,255,255
```

- hostapd announces the map in the (Re)Association Response or in an action frame
- Each side installs it with `NL80211_CMD_SET_QOS_MAP` (*stable UAPI*)
- The kernel checks exceptions, then ranges; `255,255` means "unused"

::: notes
Read the sample from hostapd's own configuration file. The last 16 numbers are eight ranges, for priorities 0 to 7: DSCP 8 to 15 goes to priority 0, 0 to 7 to priority 1, priority 2 is unused, and so on. The numbers before them are pairs: DSCP 53 goes to priority 2, and DSCP 22 to priority 6.

The map is useful in two situations. An operator may already use DSCP values that differ from RFC 8325. Or an administrator wants to demote CS6 and CS7, as the previous slide recommends.

The map is set per interface. If it exists, `cfg80211_classify8021d()` uses it before the built-in rules. A DSCP that matches no exception and no range falls through to the default rule.

It describes a mapping, not a permission. A client that ignores the map can still use any category on the uplink. Only admission control, discussed later, restricts access to a category.
:::

## FQ-CoDel runs inside mac80211, per station and TID

| Object | Scope | Role |
|---|---|---|
| `struct fq` | one per device | 4096 flows, 8192-packet limit |
| `struct fq_tin` | one per txq | the flows of one station and TID |
| `struct fq_flow` | one per hash bucket | a packet list and a byte deficit |
| CoDel state | one per flow | target 20 ms, interval 100 ms, ECN on |

::: notes
FQ means *fair queuing* and CoDel means *controlled delay*. Together they answer two questions. Which flow goes next? New flows first, then old flows, in a deficit round robin with a quantum of 300 bytes. Which packet is dropped? One that has waited too long, not one that arrives when a buffer is full.

The hash picks one of 4096 flows shared by the whole device. If the bucket already belongs to another txq, the packet goes to the default flow of its own txq. Two stations therefore never share a flow.

The CoDel target of 20 ms is higher than the 5 ms used on wired links. Wi-Fi sends in bursts, and a lower target would drop packets that are only waiting for the next aggregate.

When the device exceeds its packet or memory limit, `fq_find_fattest_flow()` finds the longest flow and drops from it, up to 32 packets at a time. A heavy download pays, not a DNS query. The memory limit is 16 MiB, or 4 MiB for a device without VHT.
:::

## Airtime is charged after the fact, by the driver

```c
/* include/net/mac80211.h, Linux 7.3 */
void ieee80211_sta_register_airtime(struct ieee80211_sta *pubsta, u8 tid,
				    u32 tx_airtime, u32 rx_airtime);
```

- Each station has one deficit per access category, in microseconds
- Transmit *and* receive time are charged by default
- `ath9k`, `ath10k`, `mt76`, and `mm81x` announce `AIRTIME_FAIRNESS`

::: notes
The scheduler needs to know what a transmission really cost, including retries at lower rates. Only the hardware knows, so the driver reports it, from TX status or from firmware counters. This function is *in-kernel API*.

Receive time counts too. An access point cannot stop a station from sending, but it can send less to a station that already used its share on the uplink. That is how a downlink scheduler influences the balance of the whole cell. The debugfs file `airtime_flags` selects what is charged: bit 0 for transmit, bit 1 for receive.

A driver that does not set `NL80211_EXT_FEATURE_AIRTIME_FAIRNESS` still gets FQ-CoDel and round-robin scheduling. It does not get fairness in time.

Drivers that leave scheduling to the firmware, such as `ath11k`, `ath12k`, and `iwlwifi`, are not in this list. Whether their firmware is fair in airtime is a vendor property. The host cannot verify it from the source.
:::

## The scheduler is a deficit round robin over stations

![D24. How ieee80211_next_txq() picks the next queue](../diagrams/D24-airtime-scheduler.dot)

::: notes
One list per access category holds the queues that have packets. The driver opens a round with `ieee80211_txq_schedule_start()`, then calls `ieee80211_next_txq()` until it returns NULL.

A station with a negative deficit is not served. It receives its weight as credit and moves to the tail. The loop continues until some station is out of debt. A slow station that used 4 ms needs many passes at 256 µs each; a fast station that used 0.2 ms is back after one. Nobody computes a rate or a percentage: equal airtime results from the bookkeeping.

The round number prevents an endless loop. Each queue is handed out once per round, even if it still has packets.

The deficit check includes the airtime that is still pending in the hardware. A station with a full hardware queue therefore cannot collect credit faster than it is charged.

Firmware that picks the station itself uses `ieee80211_txq_may_transmit()` instead: the driver asks whether this station may send now.
:::

## Weights change the shares, and hostapd can manage them

| Goal | Interface |
|---|---|
| Weight of one station | `iw dev wlan0 station set MAC airtime_weight 512` |
| Static weights by address | `airtime_mode=1`, `airtime_sta_weight=` |
| Equal or weighted share per BSS | `airtime_mode=2`, `airtime_bss_weight=` |
| Upper limit for a BSS | `airtime_mode=3`, `airtime_bss_limit=1` |

::: notes
The default weight is 256, and it is the number of microseconds a station earns each time the scheduler passes it. Only the ratio matters for the long-term share. A larger absolute value makes each turn longer, which costs latency.

The netlink attribute is `NL80211_ATTR_AIRTIME_WEIGHT` (*stable UAPI*). It is attached to a station, so it disappears when the station leaves. This is why hostapd has a policy engine in `src/ap/airtime_policy.c`.

Mode 2 is the interesting one for a product with a guest network. hostapd polls the active stations, every 200 ms by default, and computes weights so that each BSS gets its share however many stations it has. Without it, ten guests take ten shares against one private laptop. In mode 3, a BSS marked as limited cannot exceed its share, but an unlimited BSS can.

Weights have no effect if the driver does not report airtime. Check the driver first.
:::

## AQL limits how much airtime waits below the host

```c
/* net/mac80211/tx.c, ieee80211_txq_airtime_check(), Linux 7.3, abridged */
if (!txq->sta)
	return atomic_read(&local->aql_mc_pending_airtime) <
	       local->aql_txq_limit_mc;

if (atomic_read(&sta->airtime[txq->ac].aql_tx_pending) <
    sta->airtime[txq->ac].aql_limit_low)
	return true;

if (atomic_read(&local->aql_total_pending_airtime) < local->aql_threshold &&
    atomic_read(&sta->airtime[txq->ac].aql_tx_pending) <
    sta->airtime[txq->ac].aql_limit_high)
	return true;

return false;
```

::: notes
Airtime Queue Limits do for Wi-Fi what byte queue limits do for Ethernet, but in microseconds. A limit in bytes makes no sense when the rate varies by a factor of a hundred: 100 KB is one millisecond for one station and 120 ms for another.

There are two limits per station and category. Below the *low* limit, 5 ms, a station may always queue more. Between low and *high*, 12 ms, it may do so while the whole device holds less than the 24 ms threshold. One active station can therefore fill larger aggregates, and many active stations are held to 5 ms each.

Management queues are exempt, so that a deauthentication frame never waits for a budget.

The function returns true for every device that does not set `NL80211_EXT_FEATURE_AQL`. In 7.3, `ath10k` and `mt76` set it.
:::

## AQL works on an estimate, and 7.3 extends it to multicast

- At dequeue, mac80211 estimates the airtime from the last known rate
- The estimate travels in the frame's `ieee80211_tx_info` and is released at TX status
- Frames without a station are charged to one device-wide counter, limit 50 ms

::: older
Before 7.3, frames without a destination station were never limited: `ieee80211_txq_airtime_check()` returned true at once. `tx_time_mc` and `aql_mc_pending_airtime` are new in 7.3.
:::

::: notes
`ieee80211_calc_expected_tx_airtime()` cannot know the rate that the firmware will choose. It uses the last transmit rate of the station and assumes some aggregation. An estimate can be wrong without harm, because the same value is added and subtracted. The danger is a lost TX status. If a driver forgets to report a frame, its airtime stays pending for as long as the station exists, and the queue slowly stops. A growing value in the `aql` file of an idle station is the signature.

Multicast deserves its own limit. It is sent at a basic rate, so a few packets of video or discovery traffic can represent a long time on the air. Before 7.3, they could fill the hardware queue, and unicast frames waited behind them. The new counter is separate: it does not reduce the budget of stations or count toward the total threshold.
:::

## Firmware queues are out of sight, not out of the path

| Model | Who schedules stations | What the host can bound |
|---|---|---|
| Host pull (`ath9k`) | mac80211 | everything above the hardware FIFO |
| Host pull with AQL (`mt76`, `ath10k`) | mac80211, then firmware | pending airtime per station |
| Firmware scheduling (`iwlwifi`, `ath11k`, `ath12k`) | firmware | ring depth, if at all |

::: notes
The host can measure a firmware queue only from outside: time between DMA and TX completion. That measurement includes contention and retries, so it is an upper bound for the queuing delay.

How do you detect a deep firmware queue? Load the link with one TCP download and send a ping to the *same* station, then to another station. If the first ping is slow and the mac80211 backlog in `aqm` stays small, the packets wait below the host.

There is a trade-off, and vendors do not hide data out of malice. Trigger-based OFDMA and multi-user MIMO need packets for several stations at the moment of scheduling. A firmware that schedules users must hold a queue for each of them.

::: embedded
On SDIO and USB, the bus adds one more queue and one more delay. Aggregating frames on the bus improves throughput and costs latency. Measure with the traffic of your product.
:::
:::

## Admission control asks before using a category

| Mechanism | Who decides | Implemented in |
|---|---|---|
| Admission control (ACM, TSPEC) | access point grants medium time | mac80211, wpa_supplicant |
| Stream Classification Service (SCS) | client asks for a priority for a downlink flow | wpa_supplicant |
| Mirrored SCS (MSCS) | access point mirrors uplink priorities on the downlink | wpa_supplicant |
| DSCP policy | access point asks the client to mark a flow | wpa_supplicant |

::: notes
*ACM* means admission control mandatory. If the access point sets this bit for a category, a client must request a traffic specification (TSPEC) before using it. mac80211 enforces this for its own traffic: `ieee80211_downgrade_queue()` moves a packet to the next lower category until one is permitted. The control command is `NL80211_CMD_ADD_TX_TS`. When a station has used its admitted time, mac80211 downgrades the category until the next period.

SCS and MSCS solve another problem: the access point chooses the priority of downlink packets, but the Internet erases DSCP values. The client knows that a flow is a video call, so it describes the flow to the access point.

Both live in user space in wpa_supplicant 2.12.2. We found no SCS or MSCS server support documented in the hostapd 2.12.2 configuration. An access point product usually implements it with vendor code.
:::

## Prefer the stable knobs, and use debugfs to observe

| Knob | Interface | Stability |
|---|---|---|
| FQ packet, memory limit, quantum | `iw phy phy0 set txq limit 4096` | *stable UAPI* |
| Station weight | `iw … airtime_weight` | *stable UAPI* |
| FQ state | `phy0/aqm`, station `aqm` | *debug only* |
| AQL limits | `phy0/aql_txq_limit`, `aql_threshold` | *debug only* |
| AQL state | `phy0/aql_pending`, station `aql` | *debug only* |
| Airtime use | station `airtime` | *debug only* |

::: notes
The debugfs paths are relative to `/sys/kernel/debug/ieee80211/`. A station directory is `netdev:wlan0/stations/<MAC>/`.

Start by reading, in this order. `aqm`: do `fq_backlog` and `fq_overlimit` grow? Then `aql_pending`: is a category pinned at its limit? Then the station's `airtime`: who uses the medium?

The AQL files accept writes. `aql_txq_limit` takes a category number and two limits in microseconds, for example `0 2000 5000` for voice, or `mcast 20000` since 7.3. Lower limits reduce latency and shorten aggregates. Beyond some point throughput collapses, and that point depends on the device.

::: pitfall
Never ship a product that writes to debugfs. The files can change in any release, and a hardened kernel does not mount debugfs. Use a local patch to the driver or the default values instead, and document it.
:::
:::

## Source walk: from priority to budget

| Read | Question to answer |
|---|---|
| `net/mac80211/wme.c`: `ieee80211_select_queue()` | What priority does an EAPOL frame get? |
| `net/wireless/util.c`: `cfg80211_classify8021d()` | Which source wins: VLAN or DSCP? |
| `include/net/fq_impl.h`: `fq_tin_enqueue()` | Who loses packets when the limit is hit? |
| `net/mac80211/tx.c`: `ieee80211_next_txq()` | Why does `head` exist? |
| `net/mac80211/airtime.c` | Which rate is used for multicast? |

::: notes
Answers for the trainer. EAPOL gets priority 7, set before classification. The VLAN priority wins when it is not zero. The longest flow of the device loses packets, not the flow that arrives last. `head` remembers where the pass started, so that the loop ends if every queue is blocked by AQL. Without it, the function would spin with a lock held. For frames without a station, the estimate uses the lowest basic rate, which is the worst case.

Then open one driver. `mt76_txq_schedule_list()` in `drivers/net/wireless/mediatek/mt76/tx.c` shows a complete user of the API in a few dozen lines. Compare it with `ieee80211_handle_wake_tx_queue()` in `net/mac80211/util.c`, the default helper. Both contain the same loop: start a round, take the next queue, drain it, and give it back.
:::

## Common mistakes

- Raising the priority of everything: AC_VO sends without large aggregates and contends more
- Measuring latency on an idle link
- Replacing the root qdisc and expecting lower Wi-Fi latency
- Looking for airtime fairness on a driver that reports no airtime
- Blaming the slow station instead of the queue in front of the fast one

::: notes
The first mistake is common in products with "gaming mode". Voice has the shortest contention window, so many voice senders collide more often. mac80211 does not even start a Block Ack session from its own trigger for this category, so throughput also falls.

The second one hides bufferbloat completely. Always measure the round-trip time twice, idle and under load, and report the difference.

A root qdisc can help if it also shapes the traffic below the capacity of the radio. That capacity changes every second, so a fixed value is either too low or useless.

**Lab L10** uses these ideas. You read the queue counters of a loaded access point, then compare the latency of a fast station under two airtime settings. The lab needs real hardware to run live. For the classroom, it ships with data, and the lab text says how each data set was produced.
:::

## Summary and review questions

Classification chooses the category, FQ-CoDel the flow, the deficit scheduler the station, and AQL the amount in flight.

1. Which station loses throughput when airtime fairness is turned on?
2. Why is the CoDel target 20 ms and not 5 ms?
3. When may a station exceed the low AQL limit?
4. What changed for multicast in 7.3?
5. A station's `aql` shows pending airtime while it is idle. What do you suspect?
6. Why can CS6 be a security problem?

::: notes
**Answers**

1. The slow one. It falls to its share of time, and the aggregate throughput rises.
2. Wi-Fi sends in bursts. A lower target would drop packets that wait for the next aggregate.
3. When its pending airtime is below the high limit and the device total is below the threshold.
4. Frames without a station have their own pending counter and a 50 ms limit. Before, they were not limited.
5. A lost or missing TX status in the driver: the estimate was added and never released.
6. It maps to the voice category. A client can flood it and starve the others, so an access point at the edge should demote it.

For discussion: a customer asks for "maximum throughput and minimum latency" on a device with firmware scheduling. Which measurements do you need before you promise anything?
:::
