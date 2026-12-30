---
module: 13
title: Power management
part: III
minutes: 60
slides: 14
labs: L12
kernel: 7.3
---

## How does a station sleep without losing data?

After this module you can:

- follow a buffered frame from the access point (AP) queue to a sleeping station
- choose between dynamic power save, U-APSD, and TWT
- configure Wake-on-WLAN and explain each wake-up
- read a current profile and name what costs energy

::: notes
A Wi-Fi receiver uses energy when it listens, not only when a frame arrives. Saving power therefore means one thing: turn the receiver off. The difficulty is that somebody may want to talk to a station that cannot hear.

All mechanisms of this module answer the same question in different ways: who keeps the frame, and how does the station learn that it exists? In legacy power save the AP keeps it and announces it in the beacon. With Target Wake Time the two sides agree on a schedule. In system suspend the firmware keeps the link alive and decides whether the host deserves to be woken.

Keep three sleepers apart, because their problems and tools differ: the *radio* (802.11 power save), the *bus and chip* (runtime power management), and the *host* (system suspend). A product that drains its battery usually has one of the three awake when nobody expects it.
:::

## The AP keeps frames; the beacon announces them

![D30. Power-save delivery with the TIM and DTIM](../diagrams/D30-power-save-delivery.mmd)

::: notes
The station sends a null data frame with the power management (PM) bit set. From then on the AP holds its frames. Every beacon carries a traffic indication map (TIM) with one bit per association identifier (AID). Every n-th beacon is a DTIM (delivery TIM): group frames follow it immediately, so a station that wants multicast must wake for each DTIM.

A station with its bit set has two choices: announce that it is awake with a null data frame (PM=0) and receive everything, or send a PS-Poll and receive a single frame.

In mac80211 the station side of this depends on hardware flags. With `IEEE80211_HW_PS_NULLFUNC_STACK`, the host sends the null data frames and parses the TIM in `ieee80211_rx_mgmt_beacon()`. Without it, the device does both. The comment in `mac80211.h` is blunt about multicast after the DTIM: mac80211 is too slow to handle it, so the device must.

With 100 TU beacons and a DTIM period of 3, a group frame may wait 307 ms. That is the price of sleep, not a fault.
:::

## Dynamic power save trades 100 ms of listening for latency

| Mechanism | Who starts delivery | Cost |
|---|---|---|
| Legacy power save | station, after the TIM | up to one beacon interval |
| Dynamic power save | station stays awake after traffic | awake tail, 100 ms by default |
| U-APSD (WMM power save) | station trigger frame, per access category | the application must send regularly |

```sh
iw dev wlan0 get power_save
iw dev wlan0 set power_save on
```

::: notes
Pure legacy power save makes a web page unusable: each round trip waits for a beacon. Dynamic power save keeps the receiver on for a while after each frame. In `ieee80211_recalc_ps()` the default timeout is 100 ms. Software dynamic power save also requires exactly one running station interface and no AP interface on the device; otherwise mac80211 leaves it off. Devices with `IEEE80211_HW_SUPPORTS_DYNAMIC_PS` run their own algorithm, and mac80211 stays out of the way.

U-APSD (unscheduled automatic power save delivery) suits voice. The uplink packet is also a trigger: the AP answers with the buffered frames of the enabled categories, then ends the service period with the EOSP bit. `ieee80211_sta_ps_deliver_uapsd()` releases 2, 4, or 6 frames according to the negotiated service period length, or up to 128 when the station set no limit. On the station side, mac80211 uses U-APSD without waking up only for the voice category, as a comment in `ieee80211_tx_h_dynamic_ps()` explains.

`iw dev ... power_save` is stable UAPI (`NL80211_CMD_SET_POWER_SAVE`). It expresses a wish: the driver decides what it means.
:::

## Target Wake Time replaces polling with an appointment

- **Individual agreement**: one station, one schedule: wake time, interval, minimum duration
- **Broadcast agreement**: the AP announces a schedule in beacons, stations join it
- **Restricted TWT** (Wi-Fi 7): protects the service period for latency-sensitive traffic
- In Linux, firmware owns the agreement; the host only relays it

::: older
No nl80211 command lets an application request an agreement, in 6.1 or in 7.4.
:::

::: notes
Target Wake Time (TWT) comes from 802.11ah and became common with Wi-Fi 6. A sensor can sleep for minutes without listening to beacons, and the AP can spread its stations over time, which also reduces contention.

Look at what mac80211 really does. For a station, `ieee80211_recalc_twt_req()` compares the capabilities of both sides and sets `bss_conf->twt_requester`; the driver receives `BSS_CHANGED_TWT` and its firmware may then negotiate. For an AP, setup frames arrive in `ieee80211_s1g_rx_twt_setup()`, a name inherited from 802.11ah. It calls the driver's `.add_twt_setup()` and sends the answer. A broadcast request is rejected there, with the comment "broadcast TWT not supported yet".

The user-space side is thin: `NL80211_ATTR_TWT_RESPONDER` enables the responder role at AP start, and `wpa_supplicant` has a control interface command that sends setup frames, mainly for testing. Check the driver before you promise TWT in a datasheet: search it for `add_twt_setup` (AP) or `twt_requester` (station).
:::

## Fewer chains, fewer links, less power

| Level | Mechanism | Linux handle |
|---|---|---|
| Receive chains | SM power save: static or dynamic | `ieee80211_request_smps()` |
| Links | leave a link inactive | `ieee80211_set_active_links()` |
| Links | AP moves traffic away (TID-to-link mapping) | `vif->dormant_links` |
| Radios | listen on several links, exchange on one (EMLSR) | `eml_cap`, firmware |

::: notes
Spatial multiplexing (SM) power save keeps one receive chain on instead of two or more. In *static* mode the station receives a single stream. In *dynamic* mode it wakes the other chains when an RTS or another opening frame announces a larger transmission. `ieee80211_send_smps_action()` tells the peer. The feature dates from 802.11n and still matters, because each chain has its own amplifier and converter.

Multi-Link Operation (MLO) adds a level above. Power management state is kept *per link*: a station can doze on 6 GHz and stay awake on 5 GHz. The AP's beacon on one link can indicate traffic for the other links, so a sleeping station needs to follow only one of them.

mac80211 distinguishes valid, active, dormant, and suspended links in `struct ieee80211_vif`. The driver, or a debugfs write in a lab, changes the active set. Module 12 covers the data structures. The power question to ask is simple: how many receivers are on when the link is idle?
:::

## The AP side: a bounded promise

- `sta_ps_start()` marks the station and removes its queues from the scheduler
- Frames stay in the per-station queues; `txq_buffered_tids` sets the TIM bit
- Frames outside those queues: at most `STA_MAX_TX_BUFFER` (64) per access category
- Expiry after two listen intervals, and never before 10 s
- `IEEE80211_HW_AP_LINK_PS`: the device runs this state machine

::: security
The PM bit is not authenticated. A spoofed frame can put a victim to sleep in the AP's eyes.
:::

::: notes
`ieee80211_rx_h_sta_process()` checks the PM bit at the end of each frame exchange and calls `sta_ps_start()` or `sta_ps_end()`. The fast transmit path is disabled for a sleeping station. `__sta_info_recalc_tim()` recomputes the TIM bit from the queues, and `ieee80211_sta_ps_deliver_wakeup()` empties them on return.

There is a race: a station falls asleep while frames already sit in the hardware ring. Capable devices reject them, and the driver returns them with `IEEE80211_TX_STAT_TX_FILTERED` so that mac80211 can buffer them again.

The buffer is also a security topic. Research published as "Framing Frames" in 2023 showed that spoofed power-save frames make some APs queue frames and later send them under another security context. Detection: monitor frames with the PM bit set for a station that is transmitting normally from the same address, with an inconsistent signal strength. Mitigation: a current kernel and firmware, and encryption above Wi-Fi for sensitive traffic. Module 20 returns to it.
:::

## Suspend hands the connection to the firmware

![D31. System suspend and WoWLAN resume](../diagrams/D31-suspend-wowlan-resume.mmd)

::: notes
`wiphy_suspend()` in `net/wireless/sysfs.c` is the entry point, called by the power management core for the wiphy device. Everything depends on `wowlan_config`:

- *Triggers configured*: cfg80211 calls the driver with them, and the association survives.
- *No triggers*, or the driver returns 1: `cfg80211_leave_all()` disconnects every interface, then the device is stopped. Resume then means a full scan and association.

In mac80211, `__ieee80211_suspend()` cancels scans and channel availability checks, stops and flushes the queues, and tears down aggregation unless the trigger is `any`. Without Wake-on-WLAN (WoWLAN) it removes the interfaces from the driver and stops the hardware.

On resume, `ieee80211_reconfig()` rebuilds the device state when it was lost, the same function as after a firmware crash. A resume bug and a firmware recovery bug are therefore often the same bug.

`wiphy_resume()` also ages the scan results by the time spent asleep, so a daemon does not trust a list from yesterday.
:::

## Wake only for what matters, answer the rest asleep

| Need | Mechanism |
|---|---|
| Remote wake-up | `magic-packet`, `patterns` |
| Know that the link died | `disconnect` |
| Survive a group key change | GTK rekey offload: `.set_rekey_data` |
| Stay reachable by address | ARP and neighbor solicitation offload |
| Find a known network | network detection (`net-detect`) |

```sh
iw phy phy0 wowlan show
iw phy phy0 wowlan enable disconnect magic-packet
```

::: notes
Without offloads, a sleeping host wakes every few seconds. The group temporal key (GTK) changes periodically, often each hour or less, and an unanswered handshake ends the association. `NL80211_CMD_SET_REKEY_OFFLOAD` gives the firmware the key encryption key, the key confirmation key, and the replay counter so that it can answer alone.

ARP requests and IPv6 neighbor solicitations are the other regular visitors. mac80211 passes addresses through `vif_cfg.arp_addr_list` and `.ipv6_addr_change()`; the firmware replies for the host.

Network detection is a scheduled scan that runs during suspend with `nd_config`. The report says which network matched.

::: security
Rekey offload places session keys in the firmware while the host sleeps, and a pattern trigger lets anyone on the network wake the product. Treat both as part of the threat model, and rate-limit what a wake-up starts.
:::
:::

## The bus sleeps too, and it can hurt

| Bus | State | Typical symptom of a bad setting |
|---|---|---|
| PCIe | ASPM L0s, L1, L1 substates | latency spikes, link errors, device lost |
| SDIO | clock gating, card power in suspend | firmware reload at each resume |
| USB | autosuspend, remote wake-up | disconnection when idle |

::: embedded
On SDIO, WoWLAN needs `keep-power-in-suspend` and, for an in-band interrupt, `wakeup-source` in the device tree.
:::

::: notes
Runtime power management acts while the system runs. PCIe active state power management (ASPM) puts the link in a low-power state between transfers. Each exit takes microseconds to tens of microseconds, more with the L1 substates, and a board with a missing CLKREQ# signal may not come back at all. That is why several drivers have a module parameter to turn it off: `disable_aspm` in `mt7921e`, `mt7925e`, and `rtw88_pci`, `disable_aspm_l1` and `disable_aspm_l1ss` in `rtw89_pci`. Use them to confirm a diagnosis, not as the final fix.

On SDIO, a driver asks to stay powered with `sdio_set_host_pm_flags()` and `MMC_PM_KEEP_POWER`. The host controller only grants it if the board says so, through the two properties on the slide (`mmc-controller-common.yaml`).

Runtime power management calls (`pm_runtime_get_sync()` and others) are used by few Wi-Fi drivers, `wlcore` and `wil6210` among them. Most others keep the chip awake while an interface is up and rely on firmware for the rest.
:::

## The average is decided between the peaks

![I10. Current profile across DTIM periods (schematic, not measured)](../illustrations/I10-dtim-current-profile.svg)

::: notes
The drawing is schematic: it shows the order of the levels and the timing, without values. Measure your own board with a shunt or a power analyzer that samples at 10 kHz or more. A slower instrument averages the beacon peaks away.

Read it from left to right. At the first DTIM, the station wakes, receives a beacon, and sleeps. At the second, group frames follow, and the receiver stays on for them. At the third, its TIM bit is set: it wakes fully, exchanges data, and then stays awake for the dynamic power save timeout.

A first model is enough for budgets: average current = sleep current + (charge per DTIM wake-up / DTIM interval) + (charge per burst x bursts per second). It shows where to act:

- A longer DTIM period reduces the second term and delays multicast.
- Suppressing chatter (proxy ARP, multicast filtering) shortens each DTIM wake-up.
- Grouping application messages removes awake tails, often the largest term.

Lab L12 measures the delay side; the current side needs your board.
:::

## Measure wake-ups and latency, not only current

```sh
iw dev wlan0 get power_save
iw event -t                             # WoWLAN wake reason after resume
cat /sys/power/pm_wakeup_irq            # interrupt that ended suspend
cat /sys/kernel/debug/wakeup_sources    # debug only
trace-cmd record -e cfg80211:cfg80211_report_wowlan_wakeup
ping -i 0.5 -c 60 192.0.2.1             # power save on, then off
```

- Compare the ping distribution, not the average
- One unexplained wake-up per minute can cost more than all the beacons

::: notes
Correlate three sources: the current curve, the wake reason, and a capture from a second radio. The capture shows whether the station sends null data frames as expected and whether the AP sets the TIM bit.

A driver that supports it reports the reason through `ieee80211_report_wowlan_wakeup()`. User space receives it as an `NL80211_CMD_SET_WOWLAN` event, with the matching pattern index and sometimes the packet. Start `iw event` before suspend, because the event is sent once.

The ping test has a signature. With power save on and a 500 ms interval, replies are delayed by a value spread over the beacon interval: the AP waits for the next beacon to announce them. With power save off, the delay disappears. If it does not, look elsewhere, for example at ASPM or at queues.

`/sys/kernel/debug/wakeup_sources` is debug only. Do not build product telemetry on it.
:::

## Source walk: mlme.c, sta_info.c, pm.c

| Read | Question to answer |
|---|---|
| `ieee80211_recalc_ps()`, `mlme.c` | When is power save refused? |
| `ieee80211_tx_h_dynamic_ps()`, `tx.c` | What does a transmit do to a dozing radio? |
| `sta_ps_start()`, `rx.c` | Which queues change? |
| `__sta_info_recalc_tim()`, `sta_info.c` | What sets a TIM bit? |
| `__ieee80211_suspend()`, `pm.c` | What survives with WoWLAN? |
| `wiphy_suspend()`, `sysfs.c` | What does a return value of 1 mean? |

::: notes
Allow fifteen minutes. Start with the `DOC: Powersave support` and `DOC: AP support for powersaving clients` sections of `include/net/mac80211.h`: together they explain the split of work between host and device better than any single function.

Then compare with a real driver. `drivers/net/wireless/intel/iwlwifi/mld/d3.c` shows how much a complete WoWLAN implementation has to carry: patterns, keys, replay counters in both directions, and the replies prepared for ARP and neighbor solicitation. It is a good illustration of why many embedded modules advertise only a subset.

`mac80211_hwsim` exposes a `ps` file in debugfs that sends the null data and PS-Poll frames. It is useful to test the AP side without hardware. It says nothing about energy.
:::

## Common mistakes

- Disabling power save to hide a bug, and shipping that setting
- Blaming the network for delays that match the beacon interval
- Setting a DTIM period of 10 on a network that needs multicast discovery
- Expecting WoWLAN on SDIO without the device tree properties
- Measuring current with a multimeter
- Announcing TWT because the chip supports it

::: notes
The first mistake is the most common in embedded products. `iw dev wlan0 set power_save off` in a startup script fixes a latency complaint and raises the idle consumption for the life of the product. Write down why it is there, and remove it when the cause is understood.

The DTIM period belongs to the AP, not to the product. Your device will meet networks with 1, 2, 3, or more. Test with several values, and with an AP that you did not choose.

Lab L12 follows this slide (20 minutes, hardware needed). With hardware, record the wake-up reason and the effect of the DTIM period. The simulated fallback measures the delay that power save adds with DTIM periods of 1, 3, and 10, then reads wake-up reasons from a synthetic log. It gives no current values.
:::

## Summary and review questions

Sleep works because someone else keeps the frame: the AP, a schedule, or the firmware.

1. What does a DTIM beacon add to a TIM beacon?
2. When does mac80211 refuse software dynamic power save?
3. Why does a station need GTK rekey offload during suspend?
4. What happens in `wiphy_suspend()` without WoWLAN triggers?
5. Which two properties does an SDIO module need for WoWLAN?
6. A ping is slow only at low rates of traffic. First hypothesis?

::: notes
**Answers**

1. Group frames follow it. The bit for group traffic is set in the TIM, and every dozing station that wants multicast must listen.
2. When the device does not support it or does it alone, when an AP interface is running, when there is not exactly one running station interface, or when that station is not authorized or lost its beacon.
3. The AP expects an answer to the group key handshake. Without the offload, the host must wake each time, or it loses the association.
4. `cfg80211_leave_all()` disconnects all interfaces, and the driver is suspended without a connection to maintain.
5. `keep-power-in-suspend`, and `wakeup-source` when the SDIO interrupt wakes the host.
6. The station falls asleep between packets. Compare with power save off, then look at ASPM.
:::
