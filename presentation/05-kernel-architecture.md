---
module: 5
title: Kernel architecture and object model
part: II
minutes: 90
slides: 21
labs: L05
kernel: 7.3
---

## Which structure represents what, and who protects it? {.talk}

After this module you can:

- place any Wi-Fi structure in the right layer, and go from one view to the other
- say which lock protects a field, and in which context you may take it
- read an interface combination and predict an `-EBUSY`
- explain why a station pointer dies, and when

::: notes
Every later module names the structures introduced here. If a participant leaves with one drawing in mind, it should be the pair of object diagrams on the next slides.

The module answers two questions that come up in every code review. The first is *where does this state live?* The same interface is a `net_device` for the IP stack, a `wireless_dev` for cfg80211, an `ieee80211_sub_if_data` for mac80211, and an `ieee80211_vif` for the driver. The second is *who protects it?* That answer changed deeply between Linux 6.1 and 6.7, so documentation, blog posts, and older drivers often describe a model that no longer exists.

Structure layouts and lock names in this module are in-kernel API at best, and often private to one module. None of them is stable. They were read in Linux 7.3.
:::

## cfg80211 sets the rules, mac80211 plays the game

| Question | cfg80211 | mac80211 |
|---|---|---|
| Who uses it? | every Wi-Fi driver | SoftMAC drivers only |
| Upper interface | nl80211 (*stable UAPI*) | `mac80211_config_ops` |
| Lower interface | `struct cfg80211_ops` | `struct ieee80211_ops` |
| Owns | devices, BSS table, regulatory | stations, keys, queues, frames |
| Sees data frames? | no | yes |
| Directory | `net/wireless/` | `net/mac80211/` |

::: notes
cfg80211 is a configuration layer. It validates requests, keeps the state that must look the same for every device, applies regulatory rules, and reports events. It never sees a data packet.

mac80211 is a software 802.11 MAC. It implements authentication, association, power save, aggregation, encryption, and rate control for devices that leave this work to the host. From the point of view of cfg80211, mac80211 is one driver among others: it registers a single `struct cfg80211_ops`, called `mac80211_config_ops`, in `net/mac80211/cfg.c`.

This is the key to reading a stack trace. A FullMAC driver such as `brcmfmac` implements `cfg80211_ops` directly, and no `ieee80211_*` function of mac80211 appears. A SoftMAC driver implements `ieee80211_ops`, and everything between nl80211 and the driver goes through mac80211.

Be careful with prefixes: some `ieee80211_*` helpers, such as `ieee80211_channel_to_frequency()`, belong to cfg80211. The prefix does not identify the module, the directory does.
:::

## Five cfg80211 objects describe every Wi-Fi device {.talk}

![D08. cfg80211 objects. Blue: private to the kernel core. Orange: visible to drivers](../diagrams/D08-cfg80211-objects.mmd)

::: notes
Read it from the left. `struct cfg80211_registered_device`, always called `rdev` in the code, is the private view of a radio device. It embeds `struct wiphy`, the public view that drivers fill: bands, supported interface types, limits, and feature flags. User space sees it as `phy0`.

`struct wireless_dev`, or `wdev`, is one virtual interface on that device. `struct cfg80211_bss` is one network seen in a scan, and it too has a private wrapper, `struct cfg80211_internal_bss`, which holds the reference count and the age of the entry.

Note the locks written in the boxes. The BSS table has its own spinlock, `bss_lock`, because results arrive from softirq context. The rest of the control state relies on the mutex in the wiphy.

The comment above `scan_req` in `net/wireless/core.h` still says "protected by RTNL". Treat such comments as hints: the `lockdep_assert_held()` calls in the functions are the truth, because they are checked at run time.
:::

## A wireless_dev can exist without a netdev

- `wdev->netdev` is `NULL` for P2P device, NAN, and peer measurement (PD) interfaces
- `wdev->identifier` with the wiphy index gives the 64-bit wdev ID used by nl80211
- `wdev->links[]` and `valid_links` hold the per-link state of Multi-Link Operation (MLO)
- From a netdev: `dev->ieee80211_ptr`

::: pitfall
Code that walks `wiphy.wdev_list` and dereferences `wdev->netdev` without a check crashes when a P2P device interface appears.
:::

::: notes
The relation between interface and netdev is "zero or one", not "one". wpa_supplicant creates a P2P device interface on capable hardware. That interface has an address and can send action frames, but carries no data, so there is no `net_device`. `iw dev` lists it as `Unnamed/non-netdev interface`.

For this reason many nl80211 commands accept either an interface index or a wdev identifier. A client that only handles interface indexes works in the lab and fails on a phone.

The `u` union in `struct wireless_dev` keeps the state for each type of interface: SSID and connected address for a client, channel for an access point, mesh ID for a mesh point. The `links[]` array adds the state per link. For a connection without MLO, `valid_links` is zero and `links[0]` is used. This convention, where zero means "not a multi-link device", appears in every structure that MLO touched.
:::

## mac80211 mirrors them with its own objects {.talk}

![D09. mac80211 objects and their ownership](../diagrams/D09-mac80211-objects.dot)

::: notes
`struct ieee80211_local` is the device. `struct ieee80211_sub_if_data`, always called `sdata`, is an interface. `struct sta_info` is a peer: the access point when we are a client, or each client when we are an access point.

Below them, three objects are per link or per flow. `struct ieee80211_link_data` holds what belongs to one link of an interface, such as group keys and channel. `struct link_sta_info` is the same for a peer. `struct txq_info` is a transmit queue, seventeen per station: sixteen traffic identifiers and one for management frames.

Two details help when reading the code. Stations belong to the device list, not to the interface: `local->sta_list` contains the peers of all interfaces, and each entry points to its `sdata`. Pairwise keys belong to the station (`ptk[]`), and the group keys of the BSS belong to the link (`gtk[]` in `ieee80211_link_data`). The `gtk[]` of a link station is for group keys that a single peer uses to transmit, as in IBSS and mesh.

Lab L05 prints this tree from a live kernel.
:::

## Drivers see five public objects

| Public structure | Represents | Private wrapper |
|---|---|---|
| `ieee80211_hw` | the device | `ieee80211_local` |
| `ieee80211_vif` | an interface | `ieee80211_sub_if_data` |
| `ieee80211_sta` | a peer | `sta_info` |
| `ieee80211_txq` | a transmit queue | `txq_info` |
| `ieee80211_key_conf` | a key | `ieee80211_key` |

- Per link: `ieee80211_bss_conf` and `ieee80211_link_sta`

::: notes
These are declared in `include/net/mac80211.h`, the only mac80211 header a driver may include. The private structures are in `net/mac80211/ieee80211_i.h`, `sta_info.h`, and `key.h`. A driver that includes one of those will not be accepted upstream.

The public part contains what the driver needs to program the hardware. `ieee80211_vif` gives the type, the address, and the BSS configuration. `ieee80211_sta` gives the capabilities, the queues, and the association ID. `ieee80211_key_conf` gives the cipher, the index, the transmit packet number, and the key bytes.

The direction of writing matters as much as the content. Most fields are written by mac80211 and read by the driver. A few are written by the driver, before registration in `ieee80211_hw`, or during a callback, such as `hw_key_idx` and `flags` in the key. The kernel-doc comment above each structure says which.
:::

## Every interface has a default link

```c
/* net/mac80211/ieee80211_i.h, struct ieee80211_sub_if_data, Linux 7.3, abridged */
struct ieee80211_link_data deflink;
struct ieee80211_link_data __rcu *link[IEEE80211_MLD_MAX_NUM_LINKS];
```

- Without MLO: `link[0]` points to `deflink`, and `valid_links` is 0
- With MLO: one allocated structure per link; `sdata->deflink` is not used
- Same pattern in `ieee80211_vif` (`bss_conf`, `link_conf[]`) and in `sta_info`

::: pitfall
Reading `vif->bss_conf` in new code works in every test without MLO, and returns nothing useful on a multi-link connection.
:::

::: notes
Multi-Link Operation (Module 12) split everything that used to be "the" channel, "the" BSSID, or "the" group key of an interface. To avoid touching every driver at once, the developers embedded one link in the parent and kept pointers to it. Old code continued to work, and new code iterates over `link[]`.

The consequence for a reader is that three spellings of the same information coexist: `sdata->vif.bss_conf`, `sdata->deflink.conf`, and `sdata->link[0]->conf`. Without MLO they are the same object.

Stations differ in one detail: `sta_info.deflink` serves as the first link of a multi-link station, and only the additional links are allocated.

For a review, apply one rule: a function that receives a link ID must use it, and a function that has none must be able to justify which link it means.

::: older
These structures are already in 6.1, with fewer users. Per-link state continued to move out of `sdata` in later releases, so a patch rarely applies without changes across several versions.
:::
:::

## The public view is embedded in the private one {.talk}

```c
/* net/wireless/core.h, Linux 7.3 */
return container_of(wiphy, struct cfg80211_registered_device, wiphy);

/* net/mac80211/iface.c, ieee80211_if_add(), Linux 7.3 */
sdata = netdev_priv(ndev);
ndev->ieee80211_ptr = &sdata->wdev;
```

- One allocation, several views: going from one to another is pointer arithmetic
- `netdev_priv(dev)` is the `sdata`, which contains the `wdev` and the `vif`
- For drivers: `wdev_to_ieee80211_vif()`, `ieee80211_vif_to_wdev()`, `wiphy_to_ieee80211_hw()`

::: notes
The pattern is the kernel's form of inheritance. The core allocates one block, gives out a pointer to a member, and recovers the outer structure with `container_of()`. There is no lookup, and nothing extra to free.

It brings two rules. First, all views have the same lifetime: keeping a `vif` pointer is the same as keeping `sdata`. Second, the conversion never fails. Applied to a pointer that is not embedded where you think, it returns a wrong address with no warning. Checks exist only in some helpers: `wdev_to_ieee80211_vif()` returns `NULL` when the interface is not running or not known to the driver, so its result must be tested.

A `wiphy` can come from any driver. Before treating it as its own, mac80211 compares `wiphy->privid` with `mac80211_wiphy_privid`. A notifier that receives events for all network devices must do the same, as the netdev notifier in `iface.c` does.
:::

## Driver state lives at the tail of each object

:::: columns
::: column
| Object | Size set in |
|---|---|
| `hw->priv` | `ieee80211_alloc_hw()` |
| `vif->drv_priv` | `hw->vif_data_size` |
| `sta->drv_priv` | `hw->sta_data_size` |
| `txq->drv_priv` | `hw->txq_data_size` |
| `chanctx_conf->drv_priv` | `hw->chanctx_data_size` |
:::
::: column
```text
struct cfg80211_registered_device
  struct wiphy            (last member)
    priv[] =
      struct ieee80211_local
        struct ieee80211_hw   (first)
      driver private data  <- hw->priv
```
:::
::::

::: notes
The layout on the right comes from the comment in `ieee80211_alloc_hw_nm()`. One allocation holds the cfg80211 device, the mac80211 device, and the driver's own structure. That explains why "must be last" appears in so many comments: the variable-size area can only be at the end.

Sizes must be set before `ieee80211_register_hw()`, since interfaces are created from that point on. Forgetting one gives a zero-length area. The driver then writes past the object, which KASAN reports as a slab out-of-bounds write in the first `.add_interface` or `.sta_state` call.

The area is zeroed at allocation, and mac80211 clears the `vif` area again after `.remove_interface`. It does not clear it during a hardware restart (Module 7): `.add_interface` is then called for an interface whose private area still describes the dead firmware session. A driver must therefore reset its own fields in `.add_interface`.

::: older
In 6.1 the `vif` area is not cleared when an interface goes down, so state survives from one use to the next. "Works the first time only" is the usual symptom.
:::

::: embedded
The areas count once per station. On an access point with 512 clients, a 4 KB `sta` area costs 2 MB.
:::
:::

## The interface type selects behavior, not hardware

| `NL80211_IFTYPE_*` | Role | netdev |
|---|---|---|
| `STATION`, `P2P_CLIENT` | client | yes |
| `AP`, `P2P_GO` | access point, P2P group owner | yes |
| `AP_VLAN` | subset of an AP's stations, software only | yes |
| `MONITOR` | raw frames, software only | yes |
| `MESH_POINT`, `ADHOC`, `OCB` | no central AP | yes |
| `P2P_DEVICE`, `NAN`, `PD` | discovery and ranging | no |
| `NAN_DATA` | NAN data path | yes |

::: notes
The type is an attribute of the interface, chosen by user space. One radio can carry several interfaces of different types, within the limits on the next slide.

*Software only* means that mac80211 provides the type without the driver. `ieee80211_register_hw()` adds `MONITOR` for every driver, and adds `AP_VLAN` when the driver supports `AP`, unless it sets `SW_CRYPTO_CONTROL`. These types appear in `software_iftypes`, and `iw phy` prints them separately.

A P2P client is stored as `NL80211_IFTYPE_STATION` in `vif->type`, with the flag `vif->p2p` set. mac80211 makes this conversion in `ieee80211_setup_sdata()`, so a driver never tests for the P2P types there.

`WDS` still has a number, because the enumeration is UAPI, but `wiphy_register()` refuses a driver that advertises it. `NAN_DATA` appeared in the headers of 7.1, and `PD`, for peer measurement, in 7.2.
:::

## An interface combination is a promise of the driver

```text
$ iw phy phy0 info | grep -A 12 "valid interface combinations"
	valid interface combinations:
		 * #{ IBSS } <= 1, #{ managed, AP, mesh point, P2P-client, P2P-GO } <= 2048, #{ P2P-device } <= 1,
		   total <= 2050, #channels <= 1, radar detect widths: { 20 MHz (no HT), 20 MHz, 40 MHz, 80 MHz, 160 MHz, 5 MHz, 10 MHz }
[...]
```

- Each limit is a `struct ieee80211_iface_limit`: a maximum and a set of types
- `#channels` is `num_different_channels`, the number of simultaneous channels
- No combination matches: `cfg80211_check_combinations()` returns `-EBUSY`

::: notes
This is the output of a `mac80211_hwsim` radio on Linux 7.3.8. A real client chip typically prints smaller numbers and `#channels <= 2`.

A configuration is accepted if at least one combination covers it: every type in use, every count, the total, the number of channels, the radar widths, and the beacon intervals. The check runs when an interface is brought up or given a channel, not when it is created. That explains a classic support case: `iw dev wlan0 interface add ap0 type __ap` succeeds, then hostapd fails with "Device or resource busy".

`#channels <= 1` is the most frequent limit in products. The access point must then follow the channel of the client interface. If the upstream network changes channel, the local access point has to move with it, or stop.

Since 6.11, a `wiphy` can describe several radios (`n_radio`, `struct wiphy_radio`), each with its own combinations. A tri-band access point then appears as a single `phy`.
:::

## Registration publishes the device in two steps

![D10. From probe() to the first events](../diagrams/D10-device-registration.mmd)

::: notes
*Allocate* gives the driver a structure to fill. *Register* validates it and makes it visible. Between the two, nobody else can see the device, so no lock is needed.

`wiphy_register()` runs under RTNL and the wiphy mutex. It adds the device to sysfs, inserts it in the global list, creates the debugfs directory, sends the netlink event, and then applies the regulatory rules, which may disable channels.

mac80211 then creates a first interface named `wlan%d`, unless the driver sets the hardware flag `NO_AUTO_VIF`. udev usually renames it a moment later. A daemon that starts on the first event may therefore use a name that is about to change; the interface index does not change.

Registration is also the point after which callbacks can arrive. The interrupt handler, the firmware, and all driver data must be ready *before* the call to `ieee80211_register_hw()`. A driver that finishes its setup after it has a race with the network manager, which brings the interface up at once.

Removal is the mirror image: `ieee80211_unregister_hw()`, release of the hardware, then `ieee80211_free_hw()`.
:::

## The allocation checks reveal the driver contract

`ieee80211_alloc_hw_nm()` warns and returns `NULL` unless the driver provides:

- `.tx` and `.wake_tx_queue`
- `.start`, `.stop`, `.config`, and `.configure_filter`
- `.add_interface` and `.remove_interface`
- either `.sta_state` or the older `.sta_add` and `.sta_remove`, not both
- `.link_info_changed` with `.vif_cfg_changed`, or `.bss_info_changed`
- all channel context callbacks, or the three `ieee80211_emulate_*_chanctx()` helpers

::: notes
These lines of `net/mac80211/main.c` are the shortest description of what a SoftMAC driver must implement. Module 17 starts from them.

They also show the history of the API. For stations, configuration changes, and channels, an old and a new form coexist. The new forms carry more information: a state machine instead of add and remove, changes per link instead of per interface, and channel objects instead of a single global channel.

`ieee80211_register_hw()` checks more. A driver that sets `WIPHY_FLAG_SUPPORTS_MLO` must use real channel contexts, do rate control and aggregation in the device, and support management frame protection. The comment in the code explains the choice: a multi-link device is assumed to have firmware that does this work.

::: older
In 6.1, `.wake_tx_queue` was optional (mandatory since 6.2). Channel context callbacks could be omitted entirely, and mac80211 then used `.config` to set the channel. The `ieee80211_emulate_*` helpers date from 6.9.
:::
:::

## One mutex now protects the whole control plane {.talk}

![D11. Locks in the order they are taken, and the contexts that use them](../diagrams/D11-locks-and-contexts.mmd)

::: notes
The order is fixed: RTNL first, then the wiphy mutex, then spinlocks.

*RTNL* is the global lock of the network stack. It is needed to create, remove, or rename interfaces. Since it is shared by all network devices, Wi-Fi code holds it as briefly as it can: nl80211 releases it before most commands run.

*The wiphy mutex*, `wiphy->mtx`, is taken with `wiphy_lock()` or `guard(wiphy)`. It protects interfaces, stations, keys, channels, and scans of one device. cfg80211 holds it when it calls the driver. A driver callback must therefore never call `wiphy_lock()` itself: that is an immediate deadlock.

*Spinlocks* protect the state shared with the data path.

One mutex survived: `iflist_mtx`, for the interface list. A change to that list needs RTNL, the wiphy mutex, and `iflist_mtx` together, so a reader needs only one of them, or RCU. The comment at the top of `iface.c` states this rule.

::: older
Until 6.6, mac80211 also had `sta_mtx` (stations), `key_mtx` (keys), `chanctx_mtx` (channel contexts), and `mtx` (scan and off-channel work), and each `wireless_dev` had its own `mtx`, taken with `sdata_lock()`. All five are gone in 6.7. The wiphy mutex already existed in 6.1, but it was only the outer lock. When you port a driver from 6.1, look for work items that relied on one of the old mutexes: they now need the wiphy mutex, or must become a `wiphy_work`.
:::
:::

## wiphy_work runs with the lock already held

```c
/* net/wireless/core.c, cfg80211_wiphy_work(), Linux 7.3, abridged */
guard(wiphy)(&rdev->wiphy);
if (rdev->suspended)
	return;
/* ... take the first entry of rdev->wiphy_work_list ... */
wk->func(&rdev->wiphy, wk);
```

- Queue it from any context: `wiphy_work_queue(wiphy, &work)`
- Cancel it under the mutex, without deadlock: `wiphy_work_cancel()`
- Timed variants: `wiphy_delayed_work`, `wiphy_hrtimer_work` (since 6.18)

::: notes
With ordinary work items, the pattern was: queue from the interrupt, take the mutex in the handler, cancel with `cancel_work_sync()`. The last step deadlocks if the caller holds the mutex that the handler is waiting for. Working around that problem produced many subtle bugs.

A `wiphy_work` handler starts with the wiphy mutex held. If you hold the mutex, no handler is running, so removing the entry from the list is enough to cancel it. No waiting, and no deadlock.

Two properties are worth knowing. All items of a device share one list and one worker, so they run one after the other: a handler that sleeps for a second delays everything else, including the connection state machine. And no item runs while the device is suspended.

The tracepoints `wiphy_work_queue` and `wiphy_work_run` in the `cfg80211` group show both ends (*debug only*).

::: older
`struct wiphy_work` appeared in 6.5. It was also backported to the 6.1 longterm series, so 6.1.196 has it, although the original 6.1 does not. Check your exact version.
:::
:::

## The context decides what a callback may do

| Context | Example | May sleep | Protection |
|---|---|---|---|
| nl80211 request | `.add_interface`, `.set_key` | yes | wiphy mutex held |
| `wiphy_work` | connection timers, scan steps | yes | wiphy mutex held |
| Softirq, NAPI | `ieee80211_rx_napi()` | no | RCU |
| Transmit | `.tx`, `.wake_tx_queue` | no | RCU |
| Hard interrupt | `ieee80211_rx_irqsafe()` | no | none |

::: pitfall
A few configuration callbacks must be atomic as well: `.set_tim`, `.sta_notify`, `.link_sta_rc_update`. Read the kernel-doc.
:::

::: notes
The comment above `struct ieee80211_ops` says for each callback either "can sleep" or "must be atomic". This matters most on SDIO and USB, where every register access sleeps. Such a driver must hand the atomic callbacks over to a work item and return at once. A PCIe driver often gets away with a direct register write, which is why code copied from a PCIe driver breaks on another bus.

From hard interrupt context, only two functions are allowed: `ieee80211_rx_irqsafe()` and `ieee80211_tx_status_irqsafe()`. They queue the frame and let a tasklet do the work. The documentation adds a constraint that is easy to miss: a driver that uses the `_irqsafe` functions may not mix them with the others. Modern drivers use NAPI instead (Module 9).

Two debug options find mistakes here at no effort: `CONFIG_DEBUG_ATOMIC_SLEEP` and `CONFIG_PROVE_LOCKING`. The lab kernel enables lockdep, and a driver under development should never run without them.
:::

## Removing a station takes two halves and a grace period {.talk}

```c
/* net/mac80211/sta_info.c, Linux 7.3 */
int __must_check __sta_info_destroy(struct sta_info *sta)
{
	int err = __sta_info_destroy_part1(sta);
	if (err)
		return err;
	synchronize_net();
	__sta_info_destroy_part2(sta, true);
	return 0;
}
```

1. Part 1: stop aggregation, remove from hash and list, call `.sta_pre_rcu_remove`
2. Wait until every CPU has left its RCU section
3. Part 2: free keys, step the driver down to `NOTEXIST`, free the memory

::: notes
The data path finds stations with `sta_info_get()` under `rcu_read_lock()`, without taking any mutex. The removal must therefore make sure that no CPU still uses the pointer.

After part 1, no new lookup can succeed, but a CPU may have found the station a microsecond earlier. `synchronize_net()` waits for all those sections to end. After it, part 2 owns the object alone.

The order inside part 2 is a security matter. The station leaves the `AUTHORIZED` state and pending frames are flushed *before* its keys are freed. Otherwise a queued frame could be sent without encryption.

For the driver, the documentation of `.sta_state` has an unusual warning: after the callback returns, the pointer is not safe even under RCU, because no grace period is guaranteed between that moment and the release of the memory. A driver that keeps its own RCU-protected pointers must clear them earlier, in `.sta_pre_rcu_remove`, as `ath10k` and `mt76` do. `synchronize_net()` then covers them too.
:::

## Most use-after-free bugs follow four patterns

| Pattern | Fix |
|---|---|
| `sta` or `vif` pointer kept after `rcu_read_unlock()` | store an index or address, look up again |
| driver table of stations not cleared | clear it in `.sta_pre_rcu_remove` |
| work item runs after the object is gone | cancel it in the removal callback |
| firmware event for an index already reused | check the index and a generation counter |

::: security
The last one can be reached from the air when an attacker controls the timing of deauthentication. Treat it as a vulnerability, not as a rare crash.
:::

::: notes
All four have the same root: an object found through a long-lived reference that nobody told about the removal.

The lookup functions define the rule. `ieee80211_find_sta()` must be called under the RCU read lock, and its result is valid only in that section. To use a station later, keep its address or hardware index and repeat the lookup. It may return `NULL`, and that is a normal case.

For work items, prefer `wiphy_work`: cancel it with the mutex held, in `.remove_interface` or in the downward `.sta_state` transition, and the problem is solved. An ordinary `work_struct` needs `cancel_work_sync()`, which must not wait for a lock that you hold.

Firmware events are asynchronous. The device may report a frame for station 5 after the host has removed station 5 and given the index to another peer. Drivers handle this by delaying the reuse of the index, or by flushing the event queue with a command that the firmware acknowledges.

KASAN finds these bugs when they happen. To make them happen, connect and disconnect stations in a loop under traffic, on a `mac80211_hwsim` testbed or on your own device.
:::

## Source walk: core.h, ieee80211_i.h, sta_info.c

| Read | Question to answer |
|---|---|
| `struct cfg80211_registered_device` | Which fields have their own spinlock, and why? |
| `struct ieee80211_sub_if_data` | Which fields are per link, and which are not? |
| `ieee80211_alloc_hw_nm()` | Which callback is missing in your driver? |
| `wiphy_register()` | At which line does user space learn of the device? |
| `DOC: Interface list locking`, `iface.c` | What does a reader need? |
| `sta_info_insert_finish()` | What happens if the driver refuses? |
| `__sta_info_destroy_part2()` | Why are the keys freed there? |

::: notes
Allow fifteen minutes. The structures are long, so read them with a purpose: ask each pair to classify the fields of `ieee80211_sub_if_data` as "configuration", "run-time state", or "driver-visible".

`sta_info_insert_finish()` is a good example of the order of publication. The station enters the hash table first, and the driver is told next. If the driver refuses, everything is undone, and the function waits for a grace period before it frees the station, because the data path may already have seen it.

If time permits, compare `sta_info.c` in 6.1 and 7.3. The logic of removal has barely changed. The `lockdep_assert_held(&local->sta_mtx)` lines became `lockdep_assert_wiphy(local->hw.wiphy)`, and many lock and unlock pairs disappeared.
:::

## Common mistakes

- Calling `wiphy_lock()` from a callback that already holds it
- Sleeping in `.sta_notify` or `.wake_tx_queue`
- Reading `vif->bss_conf` on a multi-link interface
- Assuming that every `wdev` has a `netdev`
- Finishing driver setup after `ieee80211_register_hw()`
- Trusting a locking comment instead of a lockdep assertion

::: notes
The first mistake became more common with the move to a single mutex, because code that was correct on 6.1 (taking its own lock in a work item, then calling a mac80211 function that takes another) now blocks on itself. With `CONFIG_PROVE_LOCKING`, the kernel prints "possible recursive locking detected" the first time the path runs, even without a hang.

Lab L05 follows this slide (30 minutes). Participants use drgn on the running lab kernel to print the tree from `wiphy` to stations, then compare it with diagram D09. drgn reads kernel memory through BTF or DWARF type information, without a module and without stopping the system. The lab ends with a question on this module's subject: the drgn script takes no lock, so what could it read while a station is being removed?
:::

## Summary and review questions

Public structures are embedded in private ones. One mutex protects the control plane, and RCU protects the data path.

1. Which structure is private to cfg80211 for a device, and which part of it does the driver see?
2. Give an interface type without a netdev.
3. In what order are RTNL, the wiphy mutex, and `sta->lock` taken?
4. Why can `wiphy_work_cancel()` not deadlock?
5. Why does station removal call `synchronize_net()` between its two halves?
6. An access point interface is created but cannot start while the client interface is connected. What do you check?

::: notes
**Answers**

1. `struct cfg80211_registered_device`; the driver sees the embedded `struct wiphy`.
2. `P2P_DEVICE`, `NAN`, or `PD`.
3. RTNL, wiphy mutex, spinlock. Never the other way around.
4. The caller holds the wiphy mutex, and handlers only run with that mutex. Therefore no handler is running, and removing the entry from the list is enough.
5. A CPU in the data path may still hold a pointer obtained before the station left the hash table. The grace period lets it finish before the keys and the memory are freed.
6. The interface combinations in `iw phy`: the limit for each type, and above all `#channels`. With one channel, the access point must use the channel of the client.
:::
