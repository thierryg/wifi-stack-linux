---
module: 22
title: Performance engineering
part: VI
minutes: 60
slides: 13
labs: L21
kernel: 7.3
---

## Where is the bottleneck: air, bus, CPU, or queue?

After this module you can:

- run a test that another engineer can repeat
- read five metrics together instead of throughput alone
- isolate the limiting resource in four measurements
- choose the right setting for CPU, bus, forwarding, latency, and TCP
- report a result with its uncertainty

::: notes
At any moment one resource limits a transfer. Optimizing another one changes nothing, or makes the numbers noisier. The purpose of this module is to find that resource *before* touching a setting.

The four candidates behave differently. The *air* is shared with strangers and changes every second. The *bus* has a fixed ceiling, reached suddenly. The *CPU* shows itself in ordinary system tools. The *queue* does not limit throughput; it converts load into delay.

Keep the efficiency figures of Modules 2 and 3 in mind. A PHY rate is not a promise. Preambles, contention, and acknowledgments consume airtime, and with TCP, 60 to 70% of the PHY rate is a good result in a clean channel with aggregation. A target set above that is a specification error, not a defect.
:::

## Without a baseline, a number is only an anecdote

| Method | Repeatable | Represents the field | Use for |
|---|---|---|---|
| Conducted (cables, attenuators) | high | low | regressions, rate versus range |
| Shielded box | good | medium | CI, coexistence |
| Over the air, controlled site | medium | good | antennas, roaming |
| Field | low | complete | final validation |

- Record versions, channel, width, signal, distance, power state
- Alternate A and B: A B A B, never AAAA then BBBB
- Report the median and a confidence interval

::: notes
Start with the wired path. Measure server to AP over Ethernet first: many "Wi-Fi limits" are a slow server or a 1 Gbit/s switch port.

Alternating versions matters because the channel drifts. If you run all baseline tests in the morning and all candidate tests at noon, you compare morning and noon. With alternation, the drift affects both sides equally.

How many runs? Take ten 30-second runs of each version, skip the first seconds of each run (rate control and TCP need to converge), then compute the interval. With $n$ runs, mean $\bar{x}$ and standard deviation $s$, the 95% interval is $\bar{x} \pm t \cdot s / \sqrt{n}$, where $t$ = 2.26 for ten runs. *Worked example, invented numbers*: a mean of 400 Mbit/s with $s$ = 28 gives ±20 Mbit/s. A 3% improvement is then invisible, and claiming it would be wrong. Reduce the variance or add runs.

Throughput is rarely normally distributed: a few bad runs form a tail. Show every point, and compare medians with a rank test or a bootstrap.

::: pitfall
A conducted setup without enough attenuation saturates the receiver, or damages it. Follow the maximum input level in the module's data sheet, and stay well below it.
:::
:::

## Five metrics together tell the story

| Metric | Source | Reveals |
|---|---|---|
| Throughput | iperf3, receiver side | the symptom |
| Latency under load | ping or Flent during the transfer | queueing |
| Airtime, busy ratio | `iw dev wlan0 survey dump` | who uses the channel |
| Retry and failure ratio | `iw dev wlan0 station dump` | radio quality, rate control |
| CPU per gigabit | `mpstat`, `perf stat` | cost, and headroom |

::: notes
Compute ratios from *differences* between two samples:

- *Busy ratio* = Δ`channel busy time` / Δ`channel active time`.
- *Own share* = Δ`channel transmit time` + Δ`receive time`, over the active time. The rest of the busy time belongs to others. `NL80211_SURVEY_INFO_TIME_BSS_RX` separates reception from our own BSS when the driver reports it.
- *Retry ratio* = Δ`tx retries` / Δ`tx packets`. Its exact meaning depends on the driver: some count retries per MPDU, others per A-MPDU. Compare a device with itself, not with another chip.
- *CPU per gigabit* = busy CPU seconds per second / Gbit/s. It stays valid when throughput changes, so it is the best metric for regressions in the kernel path.

Read them together. High throughput with 200 ms latency is a queue problem. Low throughput with a 30% busy channel and idle CPUs means that the sender is not trying: look at TCP or the queue. Low throughput with 95% busy time, mostly ours, means low PHY rates or poor aggregation.

::: embedded
Add power to the list for battery products. Joules per megabyte often improves with a *higher* rate, because the radio sleeps sooner (Module 13).
:::
:::

## Four questions isolate the bottleneck

![D52. Bottleneck isolation](../diagrams/D52-bottleneck-isolation.mmd)

::: notes
Run the transfer for at least a minute, and answer the questions in the order shown, from the cheapest to the most ambiguous.

1. *CPU.* Look at each CPU separately. A system that is 25% busy on four cores can have one core at 100%, and one saturated core is enough to stop the receive path. `mpstat -P ALL 1` separates `%soft` and `%sys`.
2. *Bus.* Compare the rate with the ceiling of the bus, given two slides further on. A flat throughput curve that does not react when you shorten the distance is typical of a bus limit.
3. *Air.* The 80% threshold is a rule of thumb, not a standard: contention gaps are counted as idle, so 100% is never reached.
4. *Queue.* With an idle CPU, bus, and channel, look for frames that wait: `aqm` of the station in debugfs, and the `queues` stop mask (Module 21).

Then confirm by *moving* the bottleneck. If you think that the CPU limits, raise its frequency or reduce the packet rate, and the throughput must change. If it does not, your diagnosis is wrong. This confirmation takes two minutes and is the difference between an opinion and a result.

Lab L21 uses this diagram, on hardware.
:::

## Each tool answers one of the questions

```sh
iperf3 -s                                       # wired server
iperf3 -c 192.0.2.1 -t 60 -O 5 -P 4 -J > up.json    # upload
iperf3 -c 192.0.2.1 -t 60 -O 5 -P 4 -R -J > down.json
flent rrul -H 192.0.2.1 -l 60 -p all_scaled -o rrul.png
perf top -g                                     # where CPU time goes
perf stat -a -e cycles,instructions -- sleep 10
iw dev wlan0 survey dump                        # before and after
```

- Test both directions: the bottleneck differs
- UDP measures the path; TCP measures the path *and* its delay

::: notes
`-O 5` omits the first five seconds. `-R` reverses the direction without changing roles. `-J` writes JSON, which contains the CPU use of both ends and the TCP retransmissions: archive it instead of a screenshot. 192.0.2.1 is a documentation address; replace it.

For UDP, give a rate slightly above the expected result with `-b`. A much higher rate only measures the drop path of the sender, and starves everything else.

Flent runs standard combinations with netperf and iperf. The *RRUL* test (real-time response under load) starts four flows in each direction with different DSCP markings, and measures latency at the same time. It shows both bufferbloat and errors in the mapping to access categories (Module 10).

`perf` on a softirq-heavy workload needs `-a`, since the work is not charged to your process. Look for copies, checksums, software CCMP (`aes`, `ccm`), and spinlock contention.

Do not run iperf3 on the device under test if you can avoid it. On a small AP the generator itself takes the CPU, and the forwarding path is never tested. Put the server behind it.
:::

## CPU cost: do less per packet, then spread the rest

| Lever | Check | Note |
|---|---|---|
| GRO | `ethtool -k wlan0` | first lever for TCP receive |
| Encap, decap offload | `hwflags` in debugfs | off in monitor or 4-address cases |
| Crypto in hardware | `keys/<n>/flags` | software CCMP is expensive |
| Interrupt affinity | `/proc/interrupts` | separate Wi-Fi and Ethernet |
| Threaded NAPI | `pgrep -a napi` | lets the scheduler balance |
| RPS | `queues/rx-0/rps_cpus` | when there is one RX queue |

::: notes
The cost is mostly per packet, not per byte. That is why aggregation in software matters: mac80211 delivers frames with `napi_gro_receive()` when the driver passes a NAPI context, and GRO merges TCP segments before the IP stack sees them. A-MSDU helps for the same reason.

*Encapsulation offload* removes the 802.11 header work and lets mac80211 use a short path (Module 8, `ieee80211_8023_xmit()`). In 7.3, mt76 (mt7915, mt792x, mt7996), ath11k, and ath12k support it. A silent fallback to the normal path is a common regression after a configuration change, so record `hwflags` and the CPU cost.

*Affinity.* Put the Wi-Fi interrupt, the Ethernet interrupt, and the application on different cores, and prefer the big cores of a heterogeneous SoC. Disable `irqbalance` during tests, or you will measure its decisions.

*Threaded NAPI* moves polling from softirq context into a kernel thread. Many wireless drivers attach NAPI to a *dummy* net device, so `/sys/class/net/wlan0/threaded` does not control them. In 7.3, mt76 (PCIe and USB) enables threading itself, with a debugfs switch named `napi_threaded` on memory-mapped devices; ath10k on SNOC and ath12k call `netif_threaded_enable()`.
:::

## The bus sets a ceiling that no radio setting can move

| Bus | Raw rate | Check |
|---|---|---|
| SDIO High Speed, 4 bits, 50 MHz | 200 Mbit/s | `/sys/kernel/debug/mmc1/ios` |
| SDIO SDR50, 4 bits, 100 MHz | 400 Mbit/s | same file |
| SDIO SDR104, 4 bits, 208 MHz | 832 Mbit/s | same file |
| USB 2.0 High Speed | 480 Mbit/s | `lsusb -t` |
| USB 3, 5 Gbit/s | 4 Gbit/s after coding | `lsusb -t` |
| PCIe Gen 2, one lane | 4 Gbit/s after coding | `lspci -vv`: `LnkSta` |
| PCIe Gen 3, one lane | 7.9 Gbit/s after coding | same field |

::: notes
These are arithmetic ceilings: clock times width, minus line coding. The usable part is lower, because of commands, block gaps, and firmware headers. Expect somewhat more than half to three quarters of the raw rate on SDIO and USB 2.0, and measure yours. SDIO is also half duplex: upload and download share it.

Bus faults that look like Wi-Fi faults:

- *SDIO* fell back to a lower mode. The `ios` file shows the real clock, width, timing, and signal voltage. UHS modes need 1.8 V signaling: a missing `vqmmc-supply` or a missing `sd-uhs-sdr104` property keeps the card at 50 MHz. CRC errors in the log mean poor signal integrity, and the controller may retune or reduce the clock.
- *USB* works at 480 Mbit/s in a USB 3 port, because of the cable or a deliberate mode switch by the driver: USB 3 emits noise near 2.4 GHz.
- *PCIe* trained at a lower speed or width: compare `LnkSta` with `LnkCap`. ASPM L1 saves power but adds wake-up latency. For a test, boot with `pcie_aspm=off`, then decide with data.

SDIO performance also depends on aggregation of several frames in one transfer. brcmfmac has a `txglomsz` module parameter for this chain size.
:::

## On a router SoC, forwarding decides the result

```
table inet filter {
	flowtable ft {
		hook ingress priority 0;
		devices = { eth0, wlan0 };
	}
	chain forward {
		type filter hook forward priority 0; policy accept;
		meta l4proto { tcp, udp } flow add @ft
	}
}
```

- **Software flowtable**: established flows skip most of the IP path
- **Hardware offload** (`flags offload;`): packets skip the CPU

::: notes
An AP at 2 Gbit/s with 1500-byte packets handles about 170,000 packets per second, and each one crosses two drivers, conntrack, routing or bridging, and the firewall. A dual-core SoC has no margin for that.

The flowtable caches the decision once conntrack has established the flow (`Documentation/networking/nf_flowtable.rst`). The first packets still take the normal path, and so do fragments and expired flows, so the policy is applied. After that, per-packet rules in the forward chain are *not* evaluated for the flow. Counters, logging, and late changes of policy behave accordingly.

For hardware offload, the network stack must know the complete path down to the radio. mac80211 answers through `ieee80211_netdev_fill_forward_path()`, which calls the driver's `.net_fill_forward_path`. In 7.3, mt7915 and mt7996 implement it for the MediaTek *Wireless Ethernet Dispatch* block. The mt7915 module parameter `wed_enable` is off by default.

::: security
Offloaded packets bypass tcpdump, tc, and most monitoring. An intrusion detection system on the router becomes blind to them. Document it, and exclude the flows that must be inspected.
:::

Check with the CPU per gigabit metric: with working hardware offload, it is close to zero.
:::

## Under load, where the queue sits decides the latency

![I13. Latency under load, annotated example](../illustrations/I13-latency-under-load.svg)

::: notes
*The values are invented to show the shapes. They are not a measurement.* Lab L21 has you produce the same graph with your own device.

Both curves transfer the same file. In the first, frames wait in a FIFO inside the device: at 100 Mbit/s, a 2.5 MB buffer holds 200 ms of traffic, and a ping must wait for all of it. In the second, mac80211 keeps the frames in software, one queue per flow. Three mechanisms cooperate (Modules 8 and 10):

- *AQL* limits the airtime waiting in the device: by default 5 ms per station and access category, up to 12 ms when the total stays below 24 ms.
- *FQ* serves a sparse flow, such as ping or voice, before the bulk flows.
- *CoDel* drops packets from flows whose delay stays above 20 ms.

The bulk flow loses little. A little throughput is the price for a delay ten times smaller, and users prefer that trade.

If your device shows the first shape, check that the driver supports AQL (`airtime_flags`, and a moving `aql_pending`), and that the bottleneck really is the Wi-Fi link. If it is the DSL or fiber uplink, the queue is there, and only a shaper such as CAKE on that interface helps.
:::

## Low latency costs throughput or energy

| Action | Gains | Costs |
|---|---|---|
| `iw dev wlan0 set power_save off` | up to a beacon interval or more | energy |
| Lower AQL limits | a few ms | peak throughput |
| Smaller A-MPDU | shorter waits for others | efficiency |
| Map traffic to AC_VI, AC_VO | shorter contention | fairness |
| Clean channel, 5 or 6 GHz | most of the tail | range |
| MLO, two active links | lower tail latency | energy, hardware |

::: notes
Attack the largest term first. On an idle station with power save, a downlink frame waits for the next beacon that the station listens to: 102 ms at DTIM 1, 307 ms at DTIM 3. No queue tuning matters before that. `CONFIG_CFG80211_DEFAULT_PS` enables power save by default (Module 13).

AQL limits are debugfs settings (*debug only*). The format is `<ac> <low> <high>` in microseconds:

    echo "2 2500 5000" > /sys/kernel/debug/ieee80211/phy0/aql_txq_limit

Use them to find a value, then ask whether the driver should set a better default.

Aggregates: a full-length A-MPDU occupies the channel for up to about 5 ms. For control traffic at 1 kHz, that is too long. Drivers expose limits in different ways. The stable per-TID interface is `NL80211_CMD_SET_TID_CONFIG`, where supported: `iw dev wlan0 set tidconf tids 0x1 ampdu off`. The simulated radios refuse it with "unsupported TID configuration", which is the normal answer of a driver without support.

The tail, not the median, breaks applications. Report the 99th and 99.9th percentiles, and look for periodic spikes: background scans by the daemon take the radio off-channel for tens of milliseconds, and disappear with a different `bgscan` setting.
:::

## TCP needs enough data in flight to build aggregates

- TCP sizes bursts for about **1 ms** of data; Wi-Fi wants **several ms**
- mac80211 relaxes this: `sk_pacing_shift_update(skb->sk, 7)`: about **8 ms**
- ACKs return in bursts, after an A-MPDU: *ACK compression*
- Fewer ACKs help the reverse path: `tcp_comp_sack_*`, AP-side filtering

```sh
ss -tin dst 192.0.2.1     # cwnd, rtt, pacing_rate, delivery_rate, retrans
```

::: notes
*TCP small queues* limits what one socket may have below it, in the qdisc and the driver, to about `pacing_rate >> sk_pacing_shift`. The default shift of 10 corresponds to 1/1024 s, about 1 ms. That is perfect for Ethernet, but it starves Wi-Fi aggregation, since a frame counts until its TX status arrives. A shift of 7 allows 1/128 s, about 8 ms.

mac80211 applies `hw.tx_sk_pacing_shift`, whose default is 7, on the transmit path. A driver may change it; a value that is too low adds latency for each socket. This works only for traffic *generated* on the host. An AP forwarding packets has no local socket, so AQL and FQ do the work.

*ACK compression*: the receiver's ACKs wait for a transmission opportunity, then arrive together. A sender that clocks on ACKs then sends a burst. Pacing, used by BBR and by the `fq` qdisc, smooths it. ACKs also cost airtime: each small frame pays a full contention and preamble, so a reduction in their number raises download throughput.

::: pitfall
Do not raise `tcp_limit_output_bytes` globally because one benchmark improves. It adds queueing to each connection, on all interfaces.
:::
:::

## Source walk: four settings and their origin

| Read | Question to answer |
|---|---|
| `tx_sk_pacing_shift` in `net/mac80211/main.c` and `tx.c` | On which two paths is it applied? |
| `IEEE80211_DEFAULT_AQL_*`, `cfg80211.h` | Which limit applies to multicast? |
| `ieee80211_netdev_fill_forward_path()`, `iface.c` | When does it return an error? |
| `mt76_dma_init()`, `mt76/dma.c` | On which net device is NAPI threaded? |
| `mt76_napi_threaded_set()` | Which devices refuse it? |

Then **common mistakes**:

- Optimizing before finding the limiting resource
- Reporting the best of five runs
- Testing at one meter only, or with the AP as iperf3 server
- Leaving a "temporary" debugfs setting in the product

::: notes
Give ten minutes to the reading. The two transmit paths are the normal one and the encapsulation offload one, so the pacing setting also works when the 802.11 header is built by the device. The multicast limit is 50 ms, separate from the station limits, because multicast uses low rates and would otherwise block. The forward path requires an operation in the driver, and returns an error without it.

At one meter, the receiver may be saturated and MIMO streams are strongly correlated, so results are often *worse* than at three or five meters.

Lab L21 follows (20 minutes, hardware). Each group receives a link that underperforms and uses diagram D52 to find the reason. Groups without hardware can work from the recorded samples if the lab provides them; the simulated radios of `mac80211_hwsim` have no real airtime, so their throughput means nothing. The deliverable is one sentence, "the limit is X, because Y", with the measurement that proves it, and the confirmation test that moved the bottleneck.
:::

## Summary and review questions

Measure repeatably, find the one limiting resource, move it to prove it, and only then tune.

1. Four cores, 25% total load, low receive throughput. What do you check?
2. On SDIO, throughput is flat at 130 Mbit/s at every distance. Explain.
3. Why does a ping wait 200 ms during a download on some devices?
4. What does `sk_pacing_shift` = 7 allow, and for which traffic?
5. Why can a flowtable make a firewall rule ineffective?
6. Two versions differ by 3%, with a ±5% interval. What do you conclude?

::: notes
**Answers**

1. The load per CPU. One core can be saturated by softirq work while the others are idle. Then: GRO, offloads, affinity, and threaded NAPI.
2. The bus probably limits: a radio limit would change with distance. 130 Mbit/s is plausible for High Speed mode, whose raw rate is 200 Mbit/s before overhead. Read `/sys/kernel/debug/mmc*/ios`, then look for the reason why a UHS mode was not selected.
3. The frames wait in a FIFO in the device or firmware. Without AQL and per-flow queues, the ping must wait for all bulk data that is already queued.
4. About 8 ms of data below the socket, so that A-MPDUs can form. Only for sockets on the local host, not for forwarded packets.
5. Once a flow is in the flowtable, its packets no longer traverse the forward chain. A rule added later, or a rule that counts or logs each packet, does not see them.
6. Nothing can be concluded. Add runs, reduce the variance with a conducted setup and alternation, or state that no difference was detected.
:::
