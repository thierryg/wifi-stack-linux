---
module: 8
title: Transmit path
part: II
minutes: 105
slides: 23
labs: L08
kernel: 7.3
---

## What happens between sendto() and the antenna? {.talk}

After this module you can:

- name every queue a packet waits in, and who drains it
- tell the normal, fast, and 802.3-offload routes apart in a trace
- explain why encryption and sequence numbers come last
- follow one frame to its TX status

::: notes
This module follows one data frame down. It is the densest source walk of the course, so keep the diagram on the next slide in view and come back to it after each step.

Announce the thread that ties the module together: *mac80211 delays every decision it can*. A frame may wait tens of milliseconds in a queue. During that time the key can be replaced, the station can fall asleep, and an aggregation session can start. Anything decided at enqueue time may be wrong at dequeue time. That single idea explains the split between early and late handlers, the pull model, and most of the bugs that were fixed on the way.

The code shown is Linux 7.3. The function names are in-kernel API or static functions: they are not stable, and the callouts point out what differs on 6.1.
:::

## Three routes lead to one queue {.talk}

![D18. The transmit path: three entry routes, one set of queues, one exit](../diagrams/D18-transmit-path.mmd)

::: notes
Read the diagram from left to right. The network stack calls `ndo_start_xmit` once per packet. mac80211 then chooses a route:

- *802.3 offload*: the device builds the 802.11 header, so mac80211 passes an Ethernet frame through.
- *Fast path*: the header was computed once for this station and is copied in front of the payload.
- *Normal path*: everything is computed for this frame.

All three normally end in the same intermediate queue, `struct ieee80211_txq`. The driver later calls `ieee80211_tx_dequeue()`, which finishes the frame. The arrow between the queue and the dequeue box is the important one: it is a pull. The driver decides when it happens.

Two exceptions bypass the queue. Frames from a monitor interface never enter it, because `ieee80211_queue_skb()` returns false for them, and so do frames for which `ieee80211_get_txq()` finds no queue. Those go to the driver's `.tx` callback directly, which is why `.tx` is still mandatory.
:::

## A Wi-Fi netdev has no qdisc of its own

```c
/* net/mac80211/iface.c, Linux 7.3 */
dev->priv_flags &= ~IFF_TX_SKB_SHARING;
dev->priv_flags |= IFF_NO_QUEUE;
```

- `IFF_NO_QUEUE`: the default qdisc is `noqueue`; the stack calls the driver directly
- Queuing happens in mac80211, per station and per traffic identifier (TID)
- `tc qdisc show dev wlan0` therefore says nothing about Wi-Fi latency

::: notes
A classic Ethernet device has one queue discipline above it. That model fails for an access point: one device serves many stations whose speeds differ by a factor of a hundred. A queue above the device cannot tell them apart, so a slow station fills it and delays the others.

mac80211 therefore sets `IFF_NO_QUEUE` and does its own queuing below the netdev, where the destination station is known. The FQ-CoDel algorithm still runs, but inside mac80211 (Module 10).

You can still attach a qdisc explicitly, for example `tc qdisc replace dev wlan0 root netem delay 20ms` in a lab. In production, a second queue on top of mac80211 usually adds delay and hides the first one from your measurements.
:::

## ieee80211_subif_start_xmit() sorts multicast first

| Frame | Condition | Treatment |
|---|---|---|
| Unicast | always | `__ieee80211_subif_start_xmit()` |
| Multicast on an AP | `multicast_to_unicast` set, and ARP, IPv4, or IPv6 | one unicast copy per station |
| Multicast on an MLD AP | hardware lacks `MLO_MCAST_MULTI_LINK_TX` | one copy per link |
| Other multicast | default | one group-addressed frame |

::: notes
`ieee80211_subif_start_xmit()` is the `ndo_start_xmit` entry of ordinary interfaces. Its only job is to deal with group-addressed frames, then hand each resulting frame to `__ieee80211_subif_start_xmit()`.

Multicast to unicast conversion is a policy set by the access point daemon (`NL80211_CMD_SET_MULTICAST_TO_UNICAST`, `multicast_to_unicast=1` in hostapd). It costs airtime when there are many stations, but unicast frames are acknowledged, retried, aggregated, and sent at a high rate. For a handful of receivers it is almost always a win.

The multi-link case exists because group frames use a per-link group key. A station that sleeps on one link must still receive the frame on the other, so the same frame goes out on every active link.
:::

## Station lookup decides everything that follows

- `ieee80211_lookup_ra_sta()` maps the receiver address to a `struct sta_info`
- `ieee80211_select_queue()` maps priority to an access category (AC)
- `ieee80211_aggr_check()` may start a Block Ack session
- `sta->fast_tx`, read under RCU, decides whether the fast path is possible

::: pitfall
The lookup runs under `rcu_read_lock()`. A pointer to `sta_info` is valid only inside that section.
:::

::: notes
The receiver is not always the destination address. For a client it is the access point, for a 4-address link it is the peer, and for a mesh node it is the next hop. All later choices depend on that station: which queue, which key, which rate, which header.

`ieee80211_lookup_ra_sta()` returns an error pointer rather than failing when the station is unknown, because some frames are legitimate without one: group frames, and frames to a station that is not yet associated.

The whole function runs in the RCU read section. The station can be removed by another CPU at any time, but its memory is only freed after a grace period. Module 5 covers this lifetime. A driver that stores the `sta` pointer for later must take that into account and drop it in its removal callback.
:::

## The normal path builds each header from scratch

`ieee80211_build_hdr()`:

1. chooses the address layout from the interface type
2. sets frame control, QoS, and 4-address bits
3. drops data for unauthorized stations, except control port frames
4. removes 14 bytes of Ethernet, adds LLC/SNAP and the 802.11 header
5. fills `ieee80211_tx_info`

Used by: first frames, fragments, software TKIP, unusual EtherTypes, sleeping stations

::: notes
The normal path handles every case, and pays for it. It also gives up on offloads: before calling `ieee80211_build_hdr()`, the code calls `ieee80211_tx_skb_fixup()`, which segments GSO packets and computes checksums in software. The comment in the source says why: the frame may be fragmented or encrypted by software, so its content must be final.

Point 3 is a security control. Until the 4-way handshake completes, the station is associated but not authorized, and only frames of the control port protocol (EAPOL, `ETH_P_PAE`) may pass. The check is repeated at dequeue time, in `ieee80211_drop_unauth_port()`, because the state may have changed while the frame waited.

When you see `ieee80211_build_hdr` in a trace for bulk traffic, something disabled the fast path. That is a performance bug worth a few minutes of investigation.
:::

## The fast path copies a cached header {.talk}

`ieee80211_check_fast_xmit()` caches header, key, and offsets in `sta->fast_tx` when **all** of these hold:

- the driver sets `SUPPORT_FAST_XMIT`
- the station is authorized and uploaded to the driver
- the station is awake
- no fragmentation, unless the device does it
- no no-ACK policy on the interface
- the key type is compatible

::: notes
Nearly every frame to a given station has the same header, except for the sequence number and the packet number. `ieee80211_check_fast_xmit()` computes that header once. The `static` wrapper `ieee80211_xmit_fast()` checks that a `fast_tx` cache exists, then `__ieee80211_xmit_fast()` does the copy, sets a few fields, and queues the frame. It also keeps GSO, checksum offload, and software A-MSDU aggregation.

The interesting part is invalidation. The function is called again whenever one of its inputs changes: key installation, authorization, power-save transition, channel change, fragmentation threshold. The long comment in the function explains the locking: the check of the key and the assignment of the pointer happen under `sta->lock`, so that a CPU cannot publish a cache built from an old key after another CPU removed that key. A stale cache here would mean sending with a wrong key, or in clear text.

To see whether the fast path is active, trace `__ieee80211_xmit_fast` and `ieee80211_build_hdr` and compare the counts. (Trace the `__`-prefixed worker: `ieee80211_xmit_fast()` is `static` and gcc inlines it, so it has no ftrace entry.) That is exactly Lab L08.
:::

## 802.3 offload skips the header entirely

- The driver sets `SUPPORTS_TX_ENCAP_OFFLOAD`; the interface uses `ieee80211_dataif_8023_ops`
- `ieee80211_subif_start_xmit_8023()` queues the Ethernet frame as it is
- The frame carries `IEEE80211_TX_CTL_HW_80211_ENCAP`
- Firmware adds the 802.11 header, sequence number, and encryption

::: embedded
On small SoCs this offload often decides whether the CPU can sustain the advertised throughput.
:::

::: notes
Modern devices can turn an Ethernet frame into an 802.11 frame themselves. The host then does no header work at all, and the frame can travel from another network interface with almost no CPU cost, which is what flow offload on access points relies on.

The offload is per interface and has conditions, so a frame may still fall back. `__ieee80211_subif_start_xmit_8023()` sends the frame down the 802.11 route when the station is missing, not uploaded, or when the key is not in hardware. Look at the function's opening conditions when an offload you expected does not happen.

The observability cost is real: a monitor interface on the same device no longer sees real 802.11 headers for these frames, since the host never had them.
:::

## The payload stays, the headers move

![I07. sk_buff headroom and tailroom from 802.3 to 802.11](../illustrations/I07-skb-headroom.svg)

::: notes
An 802.11 header is larger than an Ethernet header. A QoS data header is 26 bytes, LLC/SNAP adds 8, CCMP adds 8 in front and 8 behind. To avoid a copy, the space must exist before the packet reaches Wi-Fi.

mac80211 advertises its needs through `needed_headroom` and `needed_tailroom` on the netdev, and the stack honors them when it allocates. The driver adds its own through `hw.extra_tx_headroom`, for example for a descriptor placed in front of the frame.

Forwarded packets are the usual problem. They were allocated by another device's receive path, which knew nothing of these needs. `ieee80211_skb_resize()` then reallocates, and a routing benchmark shows a copy per packet. If `pskb_expand_head` appears high in a CPU profile of an access point, look here first.
:::

## Early handlers run at enqueue, late ones at dequeue {.talk}

| Early: `invoke_tx_handlers_early()` | Late: `invoke_tx_handlers_late()` |
|---|---|
| dynamic power save | rate control (if in host) |
| association check | off-channel check, Michael MIC |
| power-save buffering | sequence number |
| control port check | fragmentation, statistics |
| key selection | encryption, duration |

Each handler returns `TX_CONTINUE`, `TX_DROP`, or `TX_QUEUED`

::: notes
The handlers used to run in one sequence. They were split when mac80211 gained intermediate queues, because some results must not be computed too early.

Early handlers answer "may this frame be sent at all, and should it wait for a sleeping station?" Late handlers produce values that depend on the moment and order of transmission.

`TX_QUEUED` means that a handler took ownership of the frame, for example to buffer it for a sleeping station. It is not an error. `TX_DROP` increments `tx_handlers_drop` on the interface, visible in debugfs.

The rate control and duration handlers are skipped when the hardware sets `HAS_RATE_CONTROL`, which is the case of most recent devices (Module 11).
:::

## Late work protects order and keys {.talk}

- Sequence and packet numbers must follow the **transmission** order
- FQ reorders flows and CoDel drops frames between enqueue and dequeue
- A number given at enqueue would create gaps and apparent replays
- The key may be replaced while the frame waits

```c
/* net/mac80211/tx.c, ieee80211_tx_dequeue(), Linux 7.3 */
/*
 * The key can be removed while the packet was queued, so need to call
 * this here to get the current key.
 */
info->control.hw_key = NULL;
r = ieee80211_tx_h_select_key(&tx);
```

::: notes
Take the packet number (PN) of CCMP or GCMP. The receiver discards any frame whose PN is not greater than the last one accepted for that TID. If the sender numbered frames at enqueue and then sent them in another order, the receiver would discard part of them as replays. The same goes for the sequence number and the Block Ack window: a frame that CoDel drops after numbering leaves a hole that the receiver waits for.

The comment quoted on the slide deals with the second reason. Between enqueue and dequeue, a rekey may have happened. The early handler selected a key, so the dequeue path selects again.

::: security
"Kr00k" and the queue attacks of "Framing Frames" (Module 20) both abuse frames that sat in a queue while the security context changed. This re-selection, and the way queues are flushed on key removal, are security code.
:::
:::

## One control block, three successive views

```c
/* include/net/mac80211.h, struct ieee80211_tx_info, Linux 7.3, abridged */
u32 flags;
u32 band:3, status_data_idr:1, status_data:13,
    hw_queue:4, tx_time_mc:1, tx_time_est:10;
union {
	struct { /* rates */ struct ieee80211_vif *vif;
		 struct ieee80211_key_conf *hw_key; u32 flags;
		 codel_time_t enqueue_time; } control;
	struct { struct ieee80211_tx_rate rates[IEEE80211_TX_MAX_RATES];
		 s32 ack_signal; u8 ampdu_ack_len, ampdu_len; /* ... */ } status;
	void *driver_data[IEEE80211_TX_INFO_DRIVER_DATA_SIZE / sizeof(void *)];
};
```

::: pitfall
Writing `driver_data` destroys `control`. Read `vif` and `hw_key` first, and clear `status` before you report.
:::

::: notes
Every `sk_buff` has a 48-byte control block, `skb->cb`, owned by whichever layer currently holds the packet. mac80211 stores `struct ieee80211_tx_info` there, reached with `IEEE80211_SKB_CB(skb)`. Forty-eight bytes are not enough for everything, so the structure is a union with a life cycle:

1. mac80211 fills `control` and passes the frame to the driver.
2. The driver reads what it needs, then may reuse the space as `driver_data`.
3. On completion the driver fills `status` and returns the frame.

`ieee80211_tx_info_clear_status()` prepares step 3. Forgetting it reports random rates to rate control. Reading `control.vif` after step 2 dereferences driver data as a pointer. Both bugs have been found in real drivers, and KASAN does not catch either, since the memory is valid.
:::

## Frames wait per station and per TID

- One `struct ieee80211_txq` for each station and TID, plus one per interface for group frames
- Inside: fair queuing between flows, and CoDel on the time spent waiting
- mac80211 sets the CoDel target to 20 ms and the interval to 100 ms
- `txq->drv_priv` belongs to the driver

```sh
cat /sys/kernel/debug/ieee80211/phy0/aqm                            # debug only
cat /sys/kernel/debug/ieee80211/phy0/netdev:wlan0/stations/*/aqm    # debug only
```

::: notes
The queues are often called *intermediate queues*, because they sit between the netdev and the hardware. Each one is a "tin" of a shared `struct fq`: packets are hashed into flows, and flows are served in turn. A DNS answer does not wait behind a file transfer to the same station.

CoDel measures how long packets waited, not how many there are. When the delay stays above the target for a full interval, it starts to drop, which makes TCP slow down. The defaults in `ieee80211_txq_setup_flows()` are more generous than the 5 ms used on wired links, because a Wi-Fi transmit opportunity may legitimately take several milliseconds.

The debugfs files show backlog, drops, marks, and overlimit counts. They are debug only: the format has changed before and will change again, so do not build a product on them.
:::

## The driver pulls, mac80211 no longer pushes

![D19. Pull-mode dequeue, from wake_tx_queue to the hardware ring](../diagrams/D19-pull-mode-dequeue.mmd)

::: notes
`.wake_tx_queue()` tells the driver that a queue has something to send. It carries no packet. The driver then asks for as many frames as its hardware can take. When the ring fills up, it stops asking, and packets stay in mac80211, where fair queuing and CoDel can still act on them.

Under the push model, mac80211 handed over each frame as it came and had to be stopped with `ieee80211_stop_queue()`. By then the hardware queue was full, and everything in it was beyond any control.

The scheduling helpers, from `ieee80211_txq_schedule_start()` to `ieee80211_txq_schedule_end()`, choose *which* station is served next according to airtime. `ieee80211_txq_airtime_check()`, at the top of `ieee80211_tx_dequeue()`, limits *how much* airtime may be pending in the device. Module 10 covers both.

::: older
The pull callback has been mandatory since Linux 6.2: `ieee80211_alloc_hw_nm()` refuses a driver without `.wake_tx_queue`. On 6.1, a driver can still omit it and receive every frame through `.tx`.
:::
:::

## A simple driver borrows the default pull loop

```c
/* net/mac80211/util.c, Linux 7.3, abridged */
void ieee80211_handle_wake_tx_queue(struct ieee80211_hw *hw,
				    struct ieee80211_txq *txq)
{
	/* ... */
	ieee80211_txq_schedule_start(hw, txq->ac);
	while ((queue = ieee80211_next_txq(hw, txq->ac))) {
		wake_tx_push_queue(local, sdata, queue);
		ieee80211_return_txq(hw, queue, false);
	}
	ieee80211_txq_schedule_end(hw, txq->ac);
}
```

- Set `.wake_tx_queue = ieee80211_handle_wake_tx_queue` and keep `.tx`
- Stop pulling with `ieee80211_stop_queue()`, resume with `ieee80211_wake_queue()`

::: notes
Making the callback mandatory did not force every old driver to be rewritten. This exported helper pulls frames and feeds them to the driver's `.tx` callback, as the push model did, until a queue is stopped. Most older drivers simply point to it, and so does our toy driver in Module 17.

The price is precision. The helper pulls until the driver says stop, so the depth of the hardware ring is the depth of the uncontrolled queue. A driver for a fast device should write its own loop and size it from ring space.

Notice that the helper uses the scheduling API. Even a trivial driver gets airtime-ordered service if it reports airtime.
:::

## Management frames take another road

| Frame | Built by | Reaches the driver through |
|---|---|---|
| Authentication, association (station) | mac80211 MLME | `ieee80211_tx_skb()` |
| Action, probe response (daemon) | user space, `NL80211_CMD_FRAME` | `ieee80211_mgmt_tx()` |
| EAPOL over nl80211 | user space, `NL80211_CMD_CONTROL_PORT_FRAME` | `ieee80211_tx_control_port()` |
| Null data (power save, probing) | mac80211 | `ieee80211_send_nullfunc()` |
| Beacon | mac80211 template | `ieee80211_beacon_get_template()` |

::: notes
A trace of an idle but connected station contains few data frames and several of these. Knowing who built a frame tells you which component to debug.

The control port deserves attention. Historically EAPOL frames went through a packet socket on the netdev, in competition with data and with no link to the key installation. `NL80211_CMD_CONTROL_PORT_FRAME` sends them over the same netlink socket as the key commands, and reports their acknowledgment. The ordering between the last handshake message and the key installation then becomes explicit.

`ieee80211_tx_control_port()` still sends the frame through `__ieee80211_subif_start_xmit()`: only the way in is different.

Beacons never enter the queues. The driver asks for a template, or for a complete beacon in software-beaconing designs, on its own schedule.
:::

## Hardware usually encrypts, software can {.talk}

`ieee80211_tx_h_encrypt()` calls the function for the cipher. Each one first asks whether hardware will do the work:

| Key flag set by the driver | Host still does |
|---|---|
| none | nothing: device adds IV, encrypts, adds MIC |
| `IEEE80211_KEY_FLAG_GENERATE_IV` | writes the IV with the packet number |
| `IEEE80211_KEY_FLAG_PUT_IV_SPACE` | reserves room for the IV |
| no `hw_key` | everything, in software |

::: notes
A driver answers in `.set_key`: returning `0` claims the key for hardware offload, `1` tells mac80211 to keep doing the crypto in software, and a negative value fails the installation (the key, and usually the connection, is rejected). `mac80211_hwsim` uses *both* paths: it returns `0` for CCMP and GCMP and then encrypts those frames itself with `ieee80211_encrypt_tx_skb()`, emulating an offload engine, and returns `1` for the remaining ciphers so mac80211's software path handles them. That is how it exercises the hardware-crypto *and* software-crypto code without any real crypto engine.

`IEEE80211_KEY_FLAG_GENERATE_IV` says who owns the packet number. With it, the host increments `key->conf.tx_pn` and writes the header. Without it, the device keeps the counter. The distinction matters after a firmware restart: whoever owns the counter must never let it go back, because reusing a packet number with the same key breaks CCMP and is catastrophic for GCMP.

Software encryption needs a linear buffer and tailroom for the MIC, so it adds a copy as well as cycles. Check for `KEY_FLAG_UPLOADED_TO_HARDWARE` in the debugfs key directory when throughput is a tenth of what you expect.
:::

## The driver boundary is a DMA descriptor

What a typical `.tx` or pull loop does with each frame:

1. read `info->control`: queue, key, rate, flags
2. map the buffer with `dma_map_single()` and check the result
3. fill a descriptor: address, length, station index, TID, key index
4. order the writes, then ring the doorbell register
5. keep the skb until the completion interrupt

::: security
The device reads host memory by address. Without an IOMMU, a compromised firmware can read all of it.
:::

::: notes
mac80211 ends here. Beyond this point each driver family has its own descriptor format and queue layout. Module 16 compares them.

Two mistakes are common in review. The first is to ignore `dma_mapping_error()`; mapping can fail under pressure, notably with a small SWIOTLB on embedded boards. The second is to free or modify the buffer before the completion.

The descriptor refers to a station and a key by index in device memory. That index must have been set up by `.sta_state` and `.set_key` first, which explains why the fast path demands an *uploaded* station.

A full ring is not an error. Leave the frame in mac80211 by not dequeuing it. Returning it is impossible once dequeued, since its sequence number has been consumed.
:::

## TX status closes the loop {.talk}

![D20. Life cycle of a TX status report](../diagrams/D20-tx-status-life-cycle.mmd)

::: notes
A Wi-Fi sender knows whether its frame arrived, which Ethernet does not. That knowledge feeds four consumers: rate control, station statistics (`iw station dump`), airtime accounting, and whoever asked for an acknowledgment report.

`ieee80211_store_ack_skb()` keeps a clone of the frame in an IDR, and stores the index in the 13-bit `status_data` field. When the status returns, `ieee80211_report_ack_skb()` finds the clone and delivers it: to the error queue of the socket for a `SCM_TXSTATUS` request, or as an nl80211 event for a frame sent by a daemon. hostapd depends on that event to know that a station received the association response.

`ieee80211_tx_status_ext()` is the general entry. It accepts a status without an skb, for devices that report statistics separately from frames. `ieee80211_tx_status_irqsafe()` is the version for hard interrupt context.

::: pitfall
A frame that the driver gives up on must be released with `ieee80211_free_txskb()`, not `kfree_skb()`. Otherwise the stored clone stays in the IDR and a daemon waits for an event that never comes.
:::
:::

## Group frames wait for DTIM and leave at a low rate

- If any station sleeps, group frames wait for the next DTIM beacon
- `HOST_BROADCAST_PS_BUFFERING`: mac80211 buffers them, at most `AP_MAX_BC_BUFFER`
- Otherwise the device releases them (`IEEE80211_TX_CTL_SEND_AFTER_DTIM`)
- They are sent at a basic or configured multicast rate, with no acknowledgment and no retry

::: notes
Here is the reason that ARP or mDNS "sometimes does not work" on Wi-Fi. A group frame can wait up to a DTIM period: with 100 TU beacons and a DTIM of 3, about 307 ms. It is then sent once, without acknowledgment, at a rate every station can decode.

The airtime cost is large. A 1500-byte frame takes about 2 ms at 6 Mb/s, and roughly 12 ms at 1 Mb/s, while the same bytes in an aggregate at 1 Gb/s take 12 microseconds. A few chatty devices on a large layer 2 network can consume a visible share of the channel.

Three remedies, in order of preference: suppress it (proxy ARP, IGMP snooping), convert it to unicast (`multicast_to_unicast`), or raise the multicast rate and remove the slowest basic rates. The last one costs range.
:::

## Source walk: tx.c, status.c, wpa.c

| Read | Question to answer |
|---|---|
| `__ieee80211_subif_start_xmit()` | Where does the route split? |
| `ieee80211_check_fast_xmit()` | Which condition fails in your setup? |
| `ieee80211_tx_dequeue()` | What is recomputed, and why? |
| `invoke_tx_handlers_late()` | What happens to an off-channel frame? |
| `ieee80211_tx_h_encrypt()`, `wpa.c` | Who writes the packet number? |
| `ieee80211_report_ack_skb()` | Which event does each frame type produce? |
| `include/net/fq_impl.h` | How is a flow chosen? |

::: notes
Allow twenty minutes, in pairs, with one question per pair, then share the answers. `net/mac80211/tx.c` has more than 6000 lines, so give participants the function names rather than asking them to scroll.

Lab L08 confirms the same path from the running system: `trace-cmd` shows both routes for the same `ping`, before and after the station is authorized.

Useful comparison for those who finish early: open the same functions in 6.1, and list what changed. The main differences are the mandatory pull model, the removal of the scheduling special cases it allowed, and multi-link handling in the multicast path.
:::

## Common mistakes

- Measuring latency with `tc -s qdisc` on `wlan0` and concluding that there is no queue
- Keeping a `sta` or `vif` pointer beyond the RCU section
- Writing `driver_data` before reading `control`
- Releasing a failed frame with `kfree_skb()`
- Dequeuing a frame without room for it in the ring
- Fixing a throughput problem in the driver when the fast path is disabled

::: notes
Ask which of these the participants have already met. The last one is the most expensive in practice. A single setting, such as a fragmentation threshold left over from a 2005 tuning guide, disables the fast path for every station. Removing one line of configuration then does more than a week of driver optimization.

Lab L08 follows this slide (35 minutes). It captures a function trace of one frame on each route in the simulated testbed, and asks participants to disable the fast path on purpose, with `iw phy phy0 set frag 512`, to see the difference.
:::

## Summary and review questions

mac80211 queues per station, numbers and encrypts late, and lets the driver pull.

1. Why does `wlan0` report a `noqueue` qdisc?
2. Name three conditions that disable the fast path.
3. Why is the packet number not assigned at enqueue?
4. What does `.wake_tx_queue` transfer to the driver?
5. Why is `.tx` still mandatory?
6. What breaks if a driver drops a frame with `kfree_skb()`?

::: notes
**Answers**

1. mac80211 sets `IFF_NO_QUEUE` because useful queuing needs the destination station, which is only known below the netdev.
2. Any three of: driver without `SUPPORT_FAST_XMIT`, station not authorized or not uploaded, station asleep, fragmentation threshold set without `SUPPORTS_TX_FRAG`, no-ACK map set, incompatible key.
3. Flows are reordered and frames may be dropped in the queue. Numbers must match the order on the air, otherwise the receiver sees replays and holes.
4. Nothing but a notification that a queue may have frames. The driver fetches them with `ieee80211_tx_dequeue()`.
5. Some frames bypass the queues, for example injected monitor frames, and the default pull helper feeds `.tx`.
6. The clone kept for the acknowledgment report is not released, and the requester never receives its status.
:::
