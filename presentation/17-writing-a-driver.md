---
module: 17
title: Writing a Wi-Fi driver
part: IV
minutes: 135
slides: 19
labs: L15, L16
kernel: 7.3
---

## What is the smallest driver that works?

After this module you can:

- write a cfg80211 driver that scans and connects
- write a mac80211 driver whose radios associate and exchange data
- name what production adds, and the callback behind each addition
- remove a driver under traffic without a use-after-free
- run the checks that reviewers will run on your patch

::: notes
The second half of the key question is *what does production add?* Keep both halves on the board. The first half takes about 450 lines per driver. The second takes the tens of thousands of lines seen in Module 16.

All excerpts of this module come from two drivers written for the course: `toyfmac.c` in Lab L15 and `toysmac.c` in Lab L16. They are complete, build on Linux 6.1, 7.3, and 7.4, and need no hardware. Keep them open next to the slides.

"Toy" describes the hardware, not the code quality. The locking, the error paths, and the removal order are those of a real driver, because these are the parts people get wrong.

Each lab gives a version with marked gaps. It compiles from the start, so that participants can fill one gap at a time and see the effect.
:::

## Two drivers, the same skeleton

![D39. Objects of the two toy drivers](../diagrams/D39-toy-driver-objects.mmd)

::: notes
Compare the two halves. In `toyfmac`, the driver owns everything: it allocates the `wiphy`, embeds the `wireless_dev`, and creates the `net_device`. In `toysmac`, mac80211 owns the interfaces. The driver allocates one `ieee80211_hw`, and never sees a `net_device`.

In both, the private data of the driver sits inside the object of the framework. `wiphy_priv()` and `hw->priv` return it without a second allocation. The consequence is a lifetime rule: after `wiphy_free()` or `ieee80211_free_hw()`, the private structure is gone too. Copy out what you need before calling them, as `toysmac_destroy()` does with its platform device.

Both drivers create a platform device as parent. It is not decoration. `cfg80211_get_drvinfo()`, behind `ethtool -i`, dereferences the parent of the wiphy. A real driver gets its parent from the bus.

The purple object is specific to the lab: it is the simulated air, two slots and a spinlock.
:::

## Six callbacks make a cfg80211 driver

```c
/* labs/L15-cfg80211-driver/solution/toyfmac.c, abridged */
static const struct cfg80211_ops toyfmac_cfg80211_ops = {
	.scan = toyfmac_scan,
	.abort_scan = toyfmac_abort_scan,
	.connect = toyfmac_connect,
	.disconnect = toyfmac_disconnect,
	.get_station = toyfmac_get_station,
	.dump_station = toyfmac_dump_station,
};

wiphy = wiphy_new(&toyfmac_cfg80211_ops, sizeof(*toy));
set_wiphy_dev(wiphy, &pdev->dev);
wiphy->interface_modes = BIT(NL80211_IFTYPE_STATION);
wiphy->bands[NL80211_BAND_2GHZ] = &toy_band;
wiphy->signal_type = CFG80211_SIGNAL_TYPE_MBM;
wiphy->max_scan_ssids = 1;
err = wiphy_register(wiphy);
```

::: notes
Everything that `iw phy` prints comes from these assignments. cfg80211 checks them for consistency at registration, then never asks again: capabilities are fixed for the life of the wiphy.

`wiphy_new()` checks pairs of callbacks, and warns about a `.connect` without a `.disconnect`, for example. Offering `.connect` rather than `.auth` and `.assoc` is what makes this a FullMAC driver: the device handles the whole association.

The band table is not `const`. The regulatory code writes flags and power limits into the channel structures. Two devices of the same driver must therefore not share one table. `toyfmac` has a single device and may use a static table; `toysmac` has two and copies it. It is a frequent bug in new drivers.

The network interface comes after the wiphy: `alloc_netdev()`, `dev->ieee80211_ptr = &toy->wdev`, then `register_netdev()`. User space can open it and scan *before* `register_netdev()` returns. So initialize the work items and locks first, and register last.
:::

## A scan result is one function call

```c
/* labs/L15-cfg80211-driver/solution/toyfmac.c, abridged */
struct cfg80211_inform_bss data = {
	.chan = &toy_channels[1],
	.signal = DBM_TO_MBM(TOY_SIGNAL_DBM),
	.boottime_ns = ktime_get_boottime_ns(),
};

return cfg80211_inform_bss_data(toy->wiphy, &data,
				CFG80211_BSS_FTYPE_PRESP, toy_bssid,
				div_u64(data.boottime_ns, NSEC_PER_USEC),
				WLAN_CAPABILITY_ESS, 100,
				ies, sizeof(ies), GFP_KERNEL);
```

- `ies` carries the network name, the rates, and the channel, as in a real beacon
- The return value holds a reference: `cfg80211_put_bss()` it

::: notes
A real FullMAC driver does exactly this with each scan event of its firmware. cfg80211 parses the elements, updates its BSS table, and answers `iw scan` from that table.

Units are the usual trap: signal is in mBm here, hundredths of a dBm, because the wiphy declared `CFG80211_SIGNAL_TYPE_MBM`. In `struct station_info` the same quantity is in dBm.

A driver with the complete frame can use `cfg80211_inform_bss_frame_data()` instead.

The toy scan honors the channel list of the request. When `iw` asks for 2412 MHz only, nothing is reported. The check of Lab L15 verifies that, since a driver that ignores the list appears to work until a daemon performs a partial scan for roaming.

::: security
The elements come from the air. A FullMAC driver receives them through a firmware event with its own length fields. Check these against the size of the event before passing a pointer to cfg80211.
:::
:::

## Complete each request exactly once

```c
/* labs/L15-cfg80211-driver/solution/toyfmac.c */
static void toyfmac_scan_complete(struct toyfmac *toy, bool aborted)
{
	struct cfg80211_scan_info info = { .aborted = aborted };
	struct cfg80211_scan_request *request;

	/* The request must be completed exactly once, whoever gets here first */
	request = xchg(&toy->scan_request, NULL);
	if (request)
		cfg80211_scan_done(request, &info);
}
```

- Three callers: the "firmware" event, `.abort_scan`, and `.ndo_stop`
- Never completed: every later scan returns `-EBUSY`
- Completed twice: use of freed memory

::: notes
cfg80211 owns the request and frees it after `cfg80211_scan_done()`. Until then it refuses another scan. This gives the driver an obligation: whatever happens, exactly one completion.

What can happen? The firmware reports the end. The user aborts. The interface goes down in the middle of the scan. The firmware crashes. A real driver has at least these four paths, and they can run at the same moment on different CPUs. The atomic exchange decides who wins.

`.ndo_stop` cancels the work with `cancel_delayed_work_sync()` before completing. Waiting there is safe only because the work never takes the wiphy mutex, which the caller already holds. If the work took it, both would wait for each other. lockdep reports that pattern even when it does not happen.

::: older
`wiphy_work` and `wiphy_delayed_work` (Linux 6.5) run with the wiphy mutex held, and have their own cancel functions. They remove most of these races. Prefer them in new code that does not need to run on 6.1.
:::
:::

## Connect: copy, wait, then report

```c
/* labs/L15-cfg80211-driver/solution/toyfmac.c, abridged */
toy->connected = true;
cfg80211_connect_bss(toy->netdev, toy_bssid, bss, NULL, 0, NULL, 0,
		     WLAN_STATUS_SUCCESS, GFP_KERNEL,
		     NL80211_TIMEOUT_UNSPECIFIED);
netif_carrier_on(toy->netdev);
```

```console
$ iw dev toy0 connect -w nobody-here
toy0 (phy #3): timed out
$ iw dev toy0 connect -w toy-ap
toy0 (phy #3): connected to 02:00:00:15:00:01
```

- `.connect` returns 0 for "started"; the result is an event

::: notes
`.connect` receives a parameter structure that belongs to the caller. It is no longer valid when the callback returns, so the driver copies the network name and the BSSID. It then starts the firmware and returns.

The result arrives later. There are three outcomes: success with `cfg80211_connect_bss()`, refusal by the access point with a status code, and no answer with `cfg80211_connect_timeout()`. Reporting nothing leaves user space waiting.

Pass the BSS entry. The simpler `cfg80211_connect_result()` lets cfg80211 look it up, but entries expire after 30 seconds. If the scan is older, the lookup fails and the kernel warns. The function takes over the reference of the entry.

The carrier follows the association, not `.ndo_open`. Without `netif_carrier_on()`, `iw` says "connected" and no packet leaves.

For a protected network, a FullMAC driver must also take the keys through `.add_key`, or announce the 4-way handshake offload. The toy driver refuses privacy instead of pretending.
:::

## mac80211 asks for eight operations

```c
/* labs/L16-mac80211-driver/solution/toysmac.c, abridged */
static const struct ieee80211_ops toysmac_ops = {
	.tx = toysmac_tx,
	.start = toysmac_start,
	.stop = toysmac_stop,
	.add_interface = toysmac_add_interface,
	.remove_interface = toysmac_remove_interface,
	.config = toysmac_config,
	.configure_filter = toysmac_configure_filter,
	.wake_tx_queue = ieee80211_handle_wake_tx_queue,
	/* one channel at a time: contexts become .config calls */
	.add_chanctx = ieee80211_emulate_add_chanctx,
	.remove_chanctx = ieee80211_emulate_remove_chanctx,
	.change_chanctx = ieee80211_emulate_change_chanctx,
	.switch_vif_chanctx = ieee80211_emulate_switch_vif_chanctx,
	/* needed by an access point */
	.bss_info_changed = toysmac_bss_info_changed,
	.get_tsf = toysmac_get_tsf,
	/* no .set_key: every cipher runs in mac80211 software */
};
```

::: notes
`ieee80211_alloc_hw_nm()` checks for the first eight and returns `NULL` with a warning if one is missing. The four `emulate` helpers are the way to say "this radio has one channel": mac80211 works with channel contexts internally and translates.

What is absent matters as much. Without `.set_key`, mac80211 encrypts and decrypts all frames, so the toy driver supports WPA2 and WPA3 without a line of cryptography. Without `.hw_scan`, mac80211 changes channel through `.config` and sends probe requests itself. Without `HAS_RATE_CONTROL`, minstrel_ht selects the rate, and depends on your TX status.

Capabilities are flags set with `ieee80211_hw_set()`. The toy sets `MFP_CAPABLE`, so protected management frames work, and `HOST_BROADCAST_PS_BUFFERING`, which makes mac80211 hold group frames for sleeping stations.

::: older
Version checks in the source: `.wake_tx_queue` became mandatory in 6.2, the emulation helpers in 6.9. `.stop` gained an argument in 6.11, and `.config` in 6.17.
:::
:::

## From insmod to the first ping

![D40. toysmac from loading to the first ping](../diagrams/D40-toy-driver-first-ping.mmd)

::: notes
Read this as the test plan of any new driver. Each step proves one capability. Registration proves the capability structures. The beacon proves the timer and the transmit path. The scan proves channel changes and receive. Authentication proves unicast and TX status. The EAPOL exchange proves data frames in both directions. The ping proves the keys.

When a step fails, do not look at later ones. For instance, "authentication timed out" with visible beacons in both directions points to unicast receive filtering or missing TX status, not to WPA.

In the lab, hostapd and wpa_supplicant run in two network namespaces. If both interfaces were in the same one, the kernel would find that both IP addresses are local, and deliver the ping through the loopback interface. It would succeed without a single frame on the air: a test that proves nothing. `iw phy ... set netns` moves the whole radio. The kernel refuses to move a wireless interface alone with `ip link`.
:::

## Transmit ends with a status

```c
/* labs/L16-mac80211-driver/solution/toysmac.c, abridged */
acked = toysmac_air(toy, skb, chan);

/* info->control is dead from here on: info->status overlays it */
ieee80211_tx_info_clear_status(info);
info->status.rates[0].count = 1;
info->status.rates[1].idx = -1;
if (info->flags & IEEE80211_TX_CTL_NO_ACK)
	info->flags |= IEEE80211_TX_STAT_NOACK_TRANSMITTED;
else if (acked)
	info->flags |= IEEE80211_TX_STAT_ACK;

ieee80211_tx_status_irqsafe(hw, skb);
```

- A dropped frame goes to `ieee80211_free_txskb()`, not `kfree_skb()`

::: notes
`toysmac_tx()` receives a finished 802.11 frame: header, sequence number, encryption, and rates. Real hardware would now map it for DMA and return; the status would come from the completion interrupt. Here the air is synchronous, so both halves are in one function.

The status feeds four consumers: rate control, station statistics, the detection of a lost peer, and user space, which waits for the acknowledgment of its management frames. If you forget it, the association still works sometimes, and rate control stays at the lowest rate.

The control block is a union. Once the status part is cleared, the `control` part, with its rates and its vif pointer, must not be read. Save what you need first.

`.tx` runs with bottom halves disabled and must not sleep. It cannot refuse a frame. A driver with a full ring stops pulling in `.wake_tx_queue`, which is why that callback exists (Module 8). The toy uses the helper from mac80211, since its ring is never full.
:::

## Receive: a private copy, a status, a safe context

```c
/* labs/L16-mac80211-driver/solution/toysmac.c, abridged */
struct sk_buff *copy = skb_copy(skb, GFP_ATOMIC);

if (!copy)
	return;		/* a lost frame: Wi-Fi copes */

skb_scrub_packet(copy, true);
memcpy(IEEE80211_SKB_RXCB(copy), status, sizeof(*status));
rx->rx_frames++;
ieee80211_rx_irqsafe(rx->hw, copy);
```

- The status holds band, frequency, signal, rate, and flags
- `RX_FLAG_DECRYPTED` is a promise: set it only if hardware decrypted

::: notes
Hardware writes the frame into a buffer that the driver posted. The simulated air must copy instead, because mac80211 modifies both the sent frame and the received one. `skb_copy()`, not `skb_clone()`: a clone shares the data.

`skb_scrub_packet()` matters only for a virtual medium. It removes the route, the firewall state, and the mark of the sending namespace, as a `veth` pair does.

There are three ways to deliver. `ieee80211_rx_irqsafe()` queues for a tasklet and works from any context. `ieee80211_rx_ni()` is for process context. `ieee80211_rx_napi()` is what a fast driver uses in its poll function. Do not mix them for one device.

::: security
Wrong status flags create vulnerabilities. If a driver sets `RX_FLAG_DECRYPTED` on a frame that arrived in the clear, mac80211 accepts it as protected. Set flags from the hardware descriptor of this very frame, never from the state of the connection.
:::
:::

## A beacon every 102.4 ms, on the TSF grid

```c
/* labs/L16-mac80211-driver/solution/toysmac.c, abridged */
/* A TBTT is a multiple of the beacon interval, in TU of 1024 us */
period = (u64)info->beacon_int * 1024 * NSEC_PER_USEC;
now = ktime_get_boottime_ns();
toy->beacon_interval = ns_to_ktime(period);
hrtimer_start(&toy->beacon_timer,
	      ns_to_ktime((div64_u64(now, period) + 1) * period),
	      HRTIMER_MODE_ABS_SOFT);

/* in the timer, for each AP interface */
skb = ieee80211_beacon_get(toy->hw, vif, 0);
if (!skb)
	return;
toysmac_air(toy, skb, chan);
```

::: notes
The target beacon transmission time (TBTT) is a multiple of the beacon interval on the TSF clock, not "100 ms after the last one". Stations that sleep compute their wake-up from it. Hence the absolute timer, aligned to a multiple. A relative timer would drift with each delay.

hostapd supplies the beacon template; `ieee80211_beacon_get()` completes it. The traffic indication map is different in each beacon, so ask for a new frame each time. The last argument is the link ID, zero without MLO.

After a beacon that announces group traffic, `ieee80211_get_buffered_bc()` returns the held frames until it returns `NULL`. If this loop is missing, ARP requests to a sleeping phone disappear, which is hard to diagnose.

The timer mode ends with `SOFT`. The callback runs in softirq context, where a lock taken with `spin_lock_bh()` elsewhere is safe. In a hard interrupt timer, the same code would deadlock.

Real devices keep this timer in hardware: the driver uploads a template, or answers an interrupt shortly before each TBTT.
:::

## What production adds, callback by callback

| Feature | Callback | New obligation |
|---|---|---|
| Station table in firmware | `.sta_state` | every step up or down, in order; no failure on the way down |
| Hardware crypto | `.set_key` | negative or 1: software fallback |
| Aggregation | `.ampdu_action` | flush on stop, then report the end |
| Own queues | `.wake_tx_queue`, `.flush` | pull until the ring is full |
| Several channels | real `.add_chanctx` family | combinations announced in the wiphy |
| Fast data path | NAPI, encapsulation offload | correct flags in each status |

::: notes
Add them in this order. Each line works without the following ones, so you can test after each step with the same script as in Lab L16.

`.sta_state` replaces the older pair `.sta_add` and `.sta_remove`; a driver may not have both. mac80211 moves a station through none, authenticated, associated, and authorized, then back. On the way down the driver cannot refuse, because the station is going away in any case.

`.set_key` is where a silent downgrade can hide. When it returns `-EOPNOTSUPP` or `-ENOSPC`, mac80211 uses software for that key without a message. Throughput collapses, and nothing else changes. A device that must control the choice sets `SW_CRYPTO_CONTROL`: an error then fails the key, and only a return value of 1 selects software.

For aggregation, `.ampdu_action` is called for the start and stop of each session and direction. On a stop, frames still in the hardware queue have to be completed or flushed before the driver calls `ieee80211_stop_tx_ba_cb_irqsafe()`.

Real channel contexts replace the four `emulate` helpers all at once. mac80211 accepts all of one kind, not a mixture.
:::

## MLO turns "the interface" into "each link"

- State moves from `vif->bss_conf` and `sta->deflink` to per-link objects
- `.vif_cfg_changed` and `.link_info_changed` replace `.bss_info_changed`
- `.change_vif_links` and `.change_sta_links` add and remove links, with old and new masks
- `.can_activate_links` may refuse a combination the radio cannot do
- `ieee80211_register_hw()` rejects MLO on a driver with emulated channel contexts, or without `HAS_RATE_CONTROL`

::: pitfall
`deflink` still compiles in an MLO driver, and describes the wrong link.
:::

::: notes
Module 14 explains the objects. For a driver author, MLO is mostly a careful conversion. Each callback that takes a `link_id` or a `link_conf` must index its own arrays, and each remaining use of `vif->bss_conf` in an MLO path is a bug.

Convert to link-aware callbacks first, with one link, and ship that. Then announce `WIPHY_FLAG_SUPPORTS_MLO`. The conditions checked at registration tell what mac80211 expects from the device: rate control, A-MPDU, protected management frames, and power-save handling for an access point.

The locking rule: link pointers in the vif and in the station are protected by RCU. In the data path, read them with `rcu_dereference()` and expect `NULL`, since a link can vanish between two frames.

mac80211_hwsim is the reference to read: `mac80211_hwsim_change_vif_links()` shows the loop over both masks, including the special case where the mask zero means "not an MLO interface", so link 0 is implied.

The toy driver has no MLO. Load `mac80211_hwsim` with `mlo=1` to experiment.
:::

## Removal is the hardest path

```c
/* labs/L16-mac80211-driver/solution/toysmac.c, abridged */
static void toysmac_destroy(struct toysmac *toy)
{
	struct platform_device *pdev = toy->pdev;

	/* First leave the air: the other radio may be transmitting */
	spin_lock_bh(&toysmac_air_lock);
	toysmac_radios[toy->idx] = NULL;
	spin_unlock_bh(&toysmac_air_lock);

	ieee80211_unregister_hw(toy->hw);	/* closes interfaces: .stop */
	ieee80211_free_hw(toy->hw);		/* frees toy */
	platform_device_unregister(pdev);
}
```

1. Stop the sources: events, timers, interrupts
2. Unregister: the framework closes interfaces and stops calling you
3. Free

::: notes
The order is "reverse of probe", with one refinement: whatever can call *into* mac80211 must stop first. Here it is the other radio. In a real driver it is the interrupt, NAPI, and the firmware event work.

The classical lifetime bugs:

- a timer or work that fires after the free; `hrtimer_cancel()` and the `_sync` cancel functions wait for a running callback;
- waiting for a work under a lock that the work needs;
- a debugfs file still open; files below `wiphy->debugfsdir` go with the wiphy;
- a frame still in the hardware ring when the station it points to is freed;
- an error path in probe that frees in the wrong order, which nobody ever ran.

Suspend uses the same machinery. Without WoWLAN, mac80211 removes the interfaces and calls `.stop` with `suspend` set, then replays the state at resume, as after a crash. A driver with a correct `.stop` and `.start` gets suspend almost free.

Lab L16 unloads the module during a flood ping three times, with KASAN enabled. Do the same on your hardware, and also pull the USB plug.
:::

## Make the driver observable from day one

```console
wpa_supplicant-475  [000] ..s1.  137.754523: toysmac_air: radio=0 fc=0x0080 freq=2437 len=105 acked=0
        <idle>-0    [000] ..s1.  137.856945: toysmac_air: radio=0 fc=0x0080 freq=2437 len=105 acked=0
        <idle>-0    [000] ..s1.  137.959395: toysmac_air: radio=0 fc=0x0080 freq=2437 len=105 acked=0
```

- Trace event for each frame, command, and firmware event: no cost when disabled
- debugfs for counters and crash injection: *debug only*, never a control interface
- `dev_coredumpv()` for a firmware dump, before the reset

::: notes
These three lines are beacons, 102.4 ms apart, from the first version of Lab L16. The `s` in the flags column says that they were sent from a softirq, as intended, and the task name is only the one that happened to be interrupted. The trace showed at a glance that the timer was right.

Define trace events in a separate header, as `toysmac_trace.h` does. They then appear beside the `mac80211:*` events, with a common clock, which answers "did mac80211 ask, or did the driver do it alone?" (Module 21).

A driver should never depend on debugfs. Creation may fail, and distributions with lockdown restrict it. That is why the return value of `debugfs_create_u32()` is not checked: there is nothing useful to do.

The toy has no firmware, so it has no core dump. In a real driver, collect it before you reset the device, in a buffer from `vmalloc()`, and hand it to `dev_coredumpv()`, which frees it later (Module 16).
:::

## Tools find most bugs before a reviewer does

| Tool | Command | Finds |
|---|---|---|
| Compiler | `make W=1` | unused code, format errors, bad kernel-doc |
| sparse | `make C=1` | endianness, `__rcu`, lock annotations |
| smatch | `make CHECK="smatch -p=kernel" C=1` | unchecked `NULL`, error paths |
| checkpatch | `scripts/checkpatch.pl --strict` | style |
| lockdep | `CONFIG_PROVE_LOCKING` | order inversions, wrong context |
| KASAN | `CONFIG_KASAN` | use after free, out of bounds |

::: notes
The first four read the code, the last two watch it run. They find different bugs, and none replaces another. Put them all in CI (Module 24): the lab kernel already has lockdep and KASAN enabled.

Sparse is particularly useful for Wi-Fi. Fields of 802.11 headers are little-endian, `__le16` and `__le64`. A missing `le16_to_cpu()` works on x86 and Arm, and breaks on a big-endian router.

Results for the two toy drivers: no compiler warning with `W=1` on the three kernels, no sparse report with the 6.1 tree, and no checkpatch error. checkpatch does warn about `LINUX_VERSION_CODE`. That is correct: version checks have no place in an upstream driver. Ours exist because the labs run on several releases. smatch was not run, as it is not part of the lab image.

When you submit, send the patch to linux-wireless, one logical change each, with the output of these tools clean. Read the archive for the review of a recent new driver first; it shows what will be asked.
:::

## Source walk: mac80211_hwsim, the reference driver

| Function | Question |
|---|---|
| `mac80211_hwsim_new_radio()` | Which capabilities depend on `mlo` and on channel contexts? |
| `mac80211_hwsim_tx()` | Where does the path to wmediumd leave the direct one? |
| `mac80211_hwsim_tx_frame_no_nl()` | What can prevent delivery to a radio? |
| `mac80211_hwsim_beacon_tx()` | How are beacons sent for each link? |
| `mac80211_hwsim_sta_state()` | When are all links activated? |
| `mac80211_hwsim_change_vif_links()` | How is a mask of zero treated? |

::: notes
The file is `drivers/net/wireless/virtual/mac80211_hwsim_main.c`, about 7,700 lines in 7.4. Allow twenty minutes in pairs, two functions per pair.

Compare each function with its toy version. `mac80211_hwsim_tx_frame_no_nl()` is `toysmac_air()` with groups, namespaces, power save, and many channel widths. Ask what the toy lost: radios that sleep, frames that collide, channels wider than 20 MHz.

hwsim is the right first place to test a new mac80211 feature, and the hostap test suite uses it for this purpose. It is not a model for everything. It has no DMA, no interrupt, and no firmware, hence nothing to teach about rings or recovery. For these, read mt76 or ath12k.

::: older
In 6.1 the driver is a single file, `drivers/net/wireless/mac80211_hwsim.c`. It moved to the `virtual` directory later.
:::
:::

## Common mistakes

- Registering before the driver is ready to be called
- Sharing one channel table between two devices
- Forgetting TX status, or freeing a frame with `kfree_skb()`
- Sleeping in `.tx`, or waiting for a work under the lock it needs
- Losing the scan request when the interface closes
- Pinging between two interfaces of the same namespace

::: notes
Now start the labs. Lab L15 has three gaps: the scan result, the successful connection, and the station statistics. Lab L16 has four: receive, TX status, the beacon, and the beacon timer. Plan 45 minutes each. Both compile unmodified, so nobody starts with a build error.

Advise participants to fill one gap, run, and look at the evidence before the next. In L16, the best first pair is the beacon and its timer: `toy_beacons` in debugfs starts to count although nobody can receive yet.

The check scripts also unload the drivers at bad moments. A solution that pings but leaves a KASAN report in `dmesg` has not passed.
:::

## Summary and review questions

A minimal driver is small. Lifetime, status reporting, and recovery make it a product.

1. Which callback tells cfg80211 that a driver is FullMAC?
2. Why must a scan be completed exactly once?
3. What does mac80211 do when a driver has no `.set_key`?
4. Name two consumers of the TX status.
5. Why is the beacon timer absolute and not relative?
6. What must stop before `ieee80211_unregister_hw()`?
7. Why do the two toy radios live in different namespaces?

::: notes
**Answers**

1. `.connect`: the device performs authentication and association. A SoftMAC stack offers `.auth` and `.assoc` instead.
2. Without completion, cfg80211 refuses all later scans. With two, the second call uses a freed request.
3. It encrypts and decrypts in software.
4. Any two of: rate control, station statistics, detection of a lost peer, and user space waiting for a management frame acknowledgment.
5. The target time is a multiple of the interval on the TSF clock. A relative timer accumulates delays, and sleeping stations would miss beacons.
6. Everything that can call into mac80211: interrupts, NAPI, timers, firmware events, and here the other radio.
7. In one namespace both addresses are local, and the ping would use the loopback interface.
:::
