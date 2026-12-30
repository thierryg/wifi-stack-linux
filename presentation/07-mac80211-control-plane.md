---
module: 7
title: mac80211 control plane
part: II
minutes: 120
slides: 26
labs: L07
kernel: 7.3
---

## How does mac80211 turn a request into a connected station?

After this module you can:

- follow an association from `ieee80211_mgd_auth()` to an open port
- say why a client connects with less than the access point offers
- explain what happens on beacon loss, channel switch, and firmware crash
- find who ended a connection, and why

::: notes
Module 6 stopped at the driver callback `.auth`. For a SoftMAC device, that callback belongs to mac80211. This module describes what comes next: the *MLME*, the MAC sublayer management entity, which exchanges management frames, tracks the state of each station, and tells the driver what to program.

The subject is the control plane only: no throughput here, and few frames per second. Correctness and ordering are what matters. Nearly everything runs with the wiphy mutex held, which makes the code easier to read than the data path.

The largest file, `mlme.c`, has about 12,000 lines, and it covers the client role only. The access point role is mostly in user space, in hostapd, with help from `cfg.c` and `sta_info.c`.
:::

## A client connection is one timer and one work item

| Field of `sdata->u.mgd` | Meaning |
|---|---|
| `auth_data` | authentication in progress, or done and waiting |
| `assoc_data` | association in progress |
| `associated` | connected at the 802.11 level |
| `timer` | next deadline of any of the above |
| `bcn_mon_timer`, `conn_mon_timer` | is the access point still there? |

- `timer` only queues `sdata->work`; `ieee80211_sta_work()` decides

::: notes
The structure is `struct ieee80211_if_managed`, "managed" being the old name of the client mode.

There is no explicit state variable for the MLME. The state is the combination: `auth_data` set means authenticating, `assoc_data` set means associating, `associated` means connected. When you debug with drgn, print these three first.

All deadlines share one timer. `run_again()` moves it only if the new deadline is earlier. The timer callback runs in softirq context, where the wiphy mutex cannot be taken, so it queues the work item. This is the pattern of Module 5: the interrupt side notes, the work side acts.

::: older
In 6.1, the same fields are protected by the mutex of the `wireless_dev`, taken with `sdata_lock()`, instead of the wiphy mutex.
:::
:::

## Authentication prepares everything, then sends one frame

`ieee80211_prep_connection()` does the work before the first frame:

1. create the station entry for the access point
2. choose mode and width, and get a channel context
3. tell the driver the BSSID, basic rates, and beacon interval
4. insert the station: `sta_state` NOTEXIST to NONE
5. cancel a scan that is running

Then `drv_mgd_prepare_tx()`, and the frame goes out.

::: notes
The entry point is `ieee80211_mgd_auth()`. One request at a time: if an association is in progress, it returns `-EBUSY`. If the client is connected, it disconnects first, and the log shows "disconnect from AP ... for new auth to ...". This is how roaming without Fast Transition loses connectivity for a moment.

An access point is represented by a `sta_info`, like any peer. Its entry exists before authentication, since the driver needs it to send the first frame.

`drv_mgd_prepare_tx()` matters for devices that share the radio between channels. It asks the firmware to stay on this channel long enough for the answer. For SAE, the requested duration is two seconds.

If the hardware is being restarted, `prep_connection` returns `-EBUSY`, and user space sees a failed connection shortly after a firmware crash.
:::

## Three tries, with a timeout that depends on the driver

| Constant in `mlme.c` | Value | Used for |
|---|---|---|
| `IEEE80211_AUTH_MAX_TRIES` | 3 | authentication |
| `IEEE80211_ASSOC_MAX_TRIES` | 3 | association |
| `IEEE80211_AUTH_TIMEOUT` | 200 ms | no TX status from the driver |
| `..._TIMEOUT_LONG`, then `_SHORT` | 500 ms, 100 ms | before and after the ACK |
| `IEEE80211_AUTH_TIMEOUT_SAE` | 2 s | the peer computes elliptic curves |
| `IEEE80211_AUTH_WAIT_ASSOC` | 5 s | user space must send `ASSOCIATE` |

::: notes
If the driver sets `REPORTS_TX_ACK_STATUS`, mac80211 knows whether the frame was acknowledged. Without an ACK, it retries at once. With an ACK, it waits only 100 milliseconds for the answer. Without that information, it waits 200 milliseconds in all cases.

After three failures, the log says "authentication with ... timed out". mac80211 also removes the BSS entry with `cfg80211_unlink_bss()`, on the assumption that the access point is out of range. The next attempt therefore needs a new scan. This surprises people who test with a filter that drops the first frames.

An access point can answer "try again later" with a comeback time (status 30). mac80211 then sets the timer to that value instead of counting a failure. This is the normal behavior when Protected Management Frames are used and the access point already has a session for this client, which it verifies with SA Query.
:::

## Five components cooperate for one association

![D15. WPA3-Personal association across processes](../diagrams/D15-wpa3-association.mmd)

::: notes
Read the diagram by responsibility. wpa_supplicant owns the cryptography: SAE, then the 4-way handshake. mac80211 owns the frames, retries, and station state. The driver only receives state changes and keys.

Note the double role of `AUTHENTICATE`: the SAE commit and the SAE confirm are two requests from user space, with the same command. mac80211 recognizes the second as a continuation, and keeps the station entry.

The station reaches ASSOC, and the carrier is on, before the handshake. Data frames are still blocked. Only the last step, AUTHORIZED, opens the port.

In a WPA2 association recorded in the lab (Linux 7.3.8), the scan took 3.7 seconds, and everything from the station entry to the connected event took 7 milliseconds. The frames of the handshake ended 11 milliseconds later. When a user complains about slow connections, the time is almost always in the scan, or in DHCP.
:::

## A trace shows who acts, and in which order

```text
ms       source    event                   (WPA3, Linux 7.3, lab VM)
7798.28  cfg80211  rdev_auth               type 4 (4 is SAE)
7799.07  mac80211  drv_sta_state 0->1
7993.91  cfg80211  rdev_auth               second request: SAE confirm
7997.56  mac80211  drv_sta_state 1->2
8068.17  cfg80211  rdev_assoc
8087.21  mac80211  drv_sta_state 2->3
8575.53  wpas      WPA: Sending EAPOL-Key 4/4
8656.83  mac80211  drv_set_key             PTK
8684.11  mac80211  drv_sta_state 3->4      the port is open
8761.55  mac80211  drv_set_key             group key
```

::: notes
These lines are an extract of the result of Lab L07, which merges the tracepoints of cfg80211 and mac80211 with the log of wpa_supplicant. The annotations are shortened. The virtual machine was running without spare CPU time, so read the order and not the durations.

Two details are worth a question to the room. The pairwise key is installed only after message 4 was sent: message 4 must leave in clear text, since the access point does not have the key yet. And the port opens before the group keys are installed: broadcast frames received in between are dropped, and nobody notices, because higher layers repeat them.

The transitions appear as numbers, 0 to 4, in the order of `enum ieee80211_sta_state`.

In the full output of this run, message 3 arrives a second time, and is answered. No second `drv_set_key` follows: this is the protection against key reinstallation at work, first in the daemon, then in the kernel.
:::

## Management frames wait in a queue for the MLME

- Reception runs in softirq context: it cannot take the wiphy mutex
- `ieee80211_rx_h_mgmt()` adds the frame to `sdata->skb_queue`, and queues `sdata->work`
- `ieee80211_iface_work()` empties the queue, then calls `ieee80211_sta_rx_queued_frame()`
- Beacons, authentication, association, deauthentication, some action frames

::: pitfall
The work returns at once during a software scan and a hardware restart. Frames wait until it is over.
:::

::: notes
Two contexts, one queue. The receive path does the checks that need no sleep: duplicate, decryption, protection. The MLME then handles the frame with the mutex.

The same work item handles, in this order: received frames, TX status of management frames, and then the timers of the interface type. Doing it all in one place means that no two of these events can race with each other.

Consequence for diagnosis: the timestamp of "deauthenticated from" in the log is that of the work, not of the frame. If the system is loaded, or if another user of the wiphy mutex is slow, the difference may be large. Compare with the capture.

::: older
The interface work was an ordinary `work_struct` on the mac80211 workqueue until `wiphy_work` arrived in 6.5. The 6.1 long-term branch received it as a backport: 6.1.196 has it.
:::
:::

## Elements are untrusted: one parser reads them all

```c
/* net/mac80211/ieee80211_i.h, Linux 7.3 */
struct ieee80211_elems_parse_params {
	enum ieee80211_conn_mode mode;
	const u8 *start;
	size_t len;
	u8 type;
	u64 filter;
	u32 crc;
	struct cfg80211_bss *bss;
	int link_id;
	bool from_ap;
};
```

- `ieee802_11_parse_elems_full()` returns pointers into the frame, or `NULL`
- `mode` hides elements that are newer than the connection
- Errors are recorded in `parse_error`, and the element is skipped

::: notes
A beacon is a list of elements: type, length, value. `parse.c` walks the list once, checks each length, and fills `struct ieee802_11_elems` with one pointer per known element. Every other function uses that structure and never walks the raw bytes.

Three complications explain the size of the file: fragmented elements longer than 255 bytes, multiple BSSID profiles with inheritance, and multi-link elements that contain a complete profile for each other link. The result is copied to a scratch buffer three times the size of the input.

::: security
This parser sees frames from any transmitter in range, before authentication. Bugs here are remotely exploitable without credentials. KUnit tests and fuzzing target it (Modules 20 and 24). When you add an element, check the length before the pointer is stored, not when it is used.
:::

::: older
In 6.1 the parser is in `util.c`, with fewer parameters.
:::
:::

## Negotiation can only go down

`ieee80211_determine_chan_mode()` starts from what the client can do:

1. parse the elements for this mode
2. compute the channel from the operation elements
3. elements conflict? One mode lower, and again
4. regulatory rules forbid the width? Narrower
5. mandatory rates not supported? One mode lower

UHR → EHT → HE → VHT → HT → legacy

::: notes
The mode is `enum ieee80211_conn_mode`, and `bw_limit` is the maximum width. They only decrease, so the loop ends.

Access points in the field send inconsistent elements: a VHT operation element that contradicts the HT one, a width that the country does not allow, a primary channel that is not part of the block. Instead of refusing, mac80211 falls back to the best mode that makes sense.

The log explains the result. Look for "regulatory prevented using AP config, downgraded" or "required MCSes not supported, disabling HE". These messages answer the frequent question "why does my Wi-Fi 6 client connect as Wi-Fi 5?". The next step is to compare the operation elements in a capture of the beacon.

Some cases end in a refusal. On 6 GHz, a connection below HE is not allowed. A basic rate or a membership selector that the client does not support also ends it, for example the selector that requires SAE hash-to-element.

::: older
6.1 has the same idea with a set of flags, `IEEE80211_CONN_DISABLE_*`. The ordered mode came in 6.9.
:::
:::

## A station climbs one state at a time

![D16. Station states of mac80211, seen from a client](../diagrams/D16-mac80211-station-states.dot)

::: notes
Blue arrows go up, purple arrows go down. The names match the four states of the standard, plus NOTEXIST, in which the driver does not know the station.

The driver sees each transition through `.sta_state`. Transitions are always between neighbors. Removing an authorized station gives four calls, one for each step down. A driver can therefore allocate at NOTEXIST to NONE, configure rates at AUTH to ASSOC, and trust the sequence.

Older drivers have `.sta_add` and `.sta_remove` instead. mac80211 calls them at AUTH to ASSOC and at ASSOC to AUTH. A driver must not provide both interfaces: registration fails with a warning.

Who triggers what is not the same for an access point. There, hostapd creates the station with `NL80211_CMD_NEW_STATION` and moves it with `SET_STATION`, and the kernel only checks the sequence.
:::

## Going up may fail, going down must not

- **Up**: the driver is told first. An error stops the transition
- **Down**: flags change first, then the driver is told. Its return value must be 0
- Leaving AUTHORIZED: wait for the data path, flush the queues, then drop the fast paths

```text
wlan0: failed moving 02:00:00:00:00:00 to auth
```

::: notes
The asymmetry in `_sta_info_move_state()` is deliberate. On the way up, resources are allocated, and the firmware may refuse, for example because its station table is full. mac80211 can then cancel the connection. On the way down, there is nothing to refuse: the station will disappear whatever the driver says.

Leaving AUTHORIZED is delicate for security. Frames that are already in the hardware queue are encrypted with a key that is about to be removed. With `set_key` offload, mac80211 calls `synchronize_net()`, then flushes the queues of the station, before it clears the fast transmit and receive paths. Otherwise frames could leave in clear text, a weakness that research has described under the name *Kr00k* for some chips.

An error of a driver on the way down produces a warning with a stack trace. The usual reason is that the firmware crashed before. The first error in the log is the one to study.
:::

## A channel context is a channel with users

| Object | Role |
|---|---|
| `struct ieee80211_chanctx_conf` | what the driver sees: center, width, RX chains |
| `local->chanctx_list` | all contexts of the device |
| `link->conf->chanctx_conf` | the context of one link (RCU) |

`ieee80211_link_use_channel()`:

- compatible context? Share it, and widen it if needed
- otherwise create one, if the interface combinations allow it

::: notes
A *channel context* represents a channel on which the radio must work. Two interfaces on the same channel share it. Two interfaces on different channels need two contexts, and a device with one radio then divides its time between them.

The driver callbacks follow the life cycle: `add_chanctx`, `assign_vif_chanctx`, `change_chanctx`, `unassign_vif_chanctx`, `remove_chanctx`. The device limits the number through `num_different_channels` in its interface combinations. Exceeding it gives `-EBUSY`, a common error when a client connects while an access point is active on another channel.

Sharing is only possible in the mode `IEEE80211_CHANCTX_SHARED`, and with compatible widths: 80 MHz and 20 MHz on the same primary channel are compatible, and the context has the wider one.

::: older
Simple drivers without channel contexts used `hw->conf.chandef` alone. Since 6.9, they must use the helpers `ieee80211_emulate_add_chanctx()` and similar. In 6.1, the list is protected by `local->chanctx_mtx`.
:::
:::

## A reservation prepares the next channel

- `ieee80211_link_reserve_chanctx()`: find or create the target, keep using the old one
- `ieee80211_link_use_reserved_context()`: switch, when all are ready
- No free context? The new one **replaces** the old one in place, once every user has reserved
- Needs `.switch_vif_chanctx`, otherwise `-EOPNOTSUPP`

::: notes
Reservations exist for channel switches. An access point announces that it will move in five beacons. The target must be available at that time, so it is checked and reserved now.

The hard case is a device with one channel and two interfaces, such as an access point and a client on the same channel. Neither can switch alone: this would require two channels. mac80211 waits until both have reserved the same new channel, then switches them together, with one call of `.switch_vif_chanctx`. If one of them does not follow, the operation fails and the interface is disconnected.

The states are in `enum ieee80211_chanctx_replace_state`. `chan.c` contains the algorithm, and it is one of the least obvious parts of mac80211. Read it with a concrete example on paper.

Devices with several radios behind one `wiphy` add a search for the radio that supports the band: `ieee80211_find_available_radio()`.
:::

## Scan in hardware if possible, in software otherwise

| | Hardware scan | Software scan |
|---|---|---|
| Callback | `.hw_scan` | none needed |
| Channel changes | firmware | `ieee80211_scan_work()` |
| Time per channel | firmware's choice | 30 ms + 30 ms active, 111 ms passive |
| With traffic | firmware's choice | back to the home channel after 125 ms |
| End | `ieee80211_scan_completed()` | the state machine |

::: notes
If the driver has `.hw_scan`, mac80211 prepares the probe request and gives everything to the firmware. If the callback returns 1, mac80211 falls back to the software scan.

The software scan is a small state machine: SET_CHANNEL, SEND_PROBE, DECISION, SUSPEND, RESUME. The client first tells the access point that it goes to sleep, with a null frame, so that the access point keeps its frames. If data is waiting in the queues, or if the absence would exceed 125 milliseconds, the scan pauses on the home channel. A long scan during a transfer is therefore normal.

Software scanning works only with a single channel. A driver with real channel contexts and no `.hw_scan` cannot scan: `-EOPNOTSUPP`.

A scan does not start while a remain-on-channel operation is pending, or while the connection is being probed. It waits, and user space sees only a long delay.

The values come from constants in `scan.c`, `HZ / 33`, `HZ / 9`, and `HZ / 8`, so they vary slightly with the timer frequency.
:::

## Remain-on-channel is a short trip elsewhere

- `NL80211_CMD_REMAIN_ON_CHANNEL`, or `NL80211_CMD_FRAME` with a frequency
- Queued in `local->roc_list`; requests for the same channel are merged
- With `.remain_on_channel`: the firmware does it, and calls `ieee80211_ready_on_channel()`
- Without: mac80211 stops the interfaces and changes the channel itself
- Used by Wi-Fi Direct, Device Provisioning Protocol, and Hotspot 2.0 queries

::: notes
Some exchanges must happen on a channel where the device has no connection: finding a Wi-Fi Direct peer, asking an access point about its services before associating. The request gives a channel and a duration.

In the software case, `ieee80211_offchannel_stop_vifs()` stops the transmit queues, waits until they are empty, tells the access point that the client sleeps, and stops beaconing if there is an access point interface. `ieee80211_offchannel_return()` does the reverse. An access point that stops beaconing, even briefly, may lose clients. Do not run Wi-Fi Direct discovery on a device that serves as an access point.

Only one trip at a time is possible, and scans and these trips exclude each other. When a provisioning tool "sometimes does nothing", check whether NetworkManager was scanning.

The event `NL80211_CMD_REMAIN_ON_CHANNEL` says when the trip starts, and `NL80211_CMD_CANCEL_REMAIN_ON_CHANNEL` when it ends. A program must not send before the first.
:::

## Two timers watch the access point

| | Beacon monitor | Connection monitor |
|---|---|---|
| Expires after | 7 beacon intervals without a beacon | 30 s without any frame or ACK |
| Then | event "beacon loss", and probe | probe |

Probe, with 500 ms for an answer:

- the driver reports ACKs: null frame, 2 tries
- otherwise: probe request, 5 tries

No answer: "Connection to AP ... lost", reason 4

::: notes
Seven beacons at the usual interval of 102.4 milliseconds is about 0.7 seconds. A loss of beacons is not a disconnection. It starts a verification, `ieee80211_mgd_probe_ap()`. Interference often hides beacons, which are never retransmitted, while data still passes thanks to retries.

The four values are module parameters of mac80211: `beacon_loss_count`, `probe_wait_ms`, `max_nullfunc_tries`, `max_probe_tries`. They exist for experiments. Changing them in a product usually hides another problem.

Two flags move this work to the firmware. `IEEE80211_HW_CONNECTION_MONITOR` disables both timers. `IEEE80211_VIF_BEACON_FILTER` disables the first, since the host no longer sees every beacon. The driver then reports with `ieee80211_beacon_loss()` or `ieee80211_connection_loss()`. The first starts a probe, the second disconnects without one.

The signal of each beacon enters a moving average, which triggers the CQM events that wpa_supplicant uses for roaming.
:::

## A channel switch is a promise to keep

- The access point announces: new channel, countdown, "stop transmitting" or not
- `ieee80211_sta_process_chanswitch()` checks, reserves the channel, and starts
- The driver switches (`.channel_switch`), or mac80211 does it with a timer
- The connection is confirmed by the **first beacon on the new channel**
- Another band, a forbidden channel, no channel context: disconnect

::: security
A false announcement moves clients away. Linux 7.3 obeys only beacons and protected action frames. For an unprotected one, it stops transmitting at most until the next beacon.
:::

::: notes
The typical cause is radar detection on 5 GHz (Module 13): the access point must leave the channel quickly, and announces the new one with a Channel Switch Announcement.

The function knows the source of the announcement, `enum ieee80211_csa_source`: beacon, protected action frame, unprotected action frame, or information from another link. The comment in the code is explicit: "We don't really trust public action frames". Beacon protection, if used, closes the remaining hole, since a beacon without it can be forged.

The flag `csa.waiting_bcn` marks the time between the switch and the first beacon. If the beacon never comes, the beacon monitor ends the connection.

::: older
6.1 does not distinguish the sources. It processes an unprotected action frame like a beacon, unless management frame protection has discarded it earlier. This is one good reason to require MFP on products with old kernels.
:::
:::

## Keys are installed once, in hardware when possible

- `ieee80211_key_link()` → `ieee80211_key_replace()` → `drv_set_key(SET_KEY)`
- Return 0: hardware does it. `-ENOSPC`, `-EOPNOTSUPP`, or 1: software for the ciphers mac80211 knows
- `KEY_FLAG_UPLOADED_TO_HARDWARE` tells which; debugfs shows it
- Same key again? Ignored, with a constant-time comparison

::: security
Reinstalling a key would reset its packet number. Refusing it is the kernel's defense against KRACK.
:::

::: notes
A return value of 1 means "use software, and this is expected", so mac80211 stays silent. Any other error prints "failed to set key (...) to hardware", and then uses software too, unless the driver set `SW_CRYPTO_CONTROL`, in which case the installation fails.

The fallback works, but it costs CPU time, and on a small processor it divides the throughput by a large factor. If a product is slow only with some access points, compare the ciphers, then look at the files `flags` in `/sys/kernel/debug/ieee80211/phy0/keys/`.

Two other protections are in the same function. The cipher of a pairwise key cannot change during a rekey. Each key receives a unique number, its *color*, and fragments received under different colors are never assembled. This closes the mixed key attack of FragAttacks.

In 7.3, an identical key returns `-EALREADY` inside mac80211. The comment in the code says it plainly: "Silently accept key re-installation without really installing the new version of the key".

::: older
6.1 holds `local->key_mtx` here.
:::
:::

## Drivers learn about changes through bit masks

```c
/* include/net/mac80211.h, Linux 7.3, callback signatures */
void (*vif_cfg_changed)(struct ieee80211_hw *hw,
			struct ieee80211_vif *vif, u64 changed);
void (*link_info_changed)(struct ieee80211_hw *hw,
			  struct ieee80211_vif *vif,
			  struct ieee80211_bss_conf *info, u64 changed);
```

| Callback | Examples of `BSS_CHANGED_*` |
|---|---|
| `vif_cfg_changed` | `ASSOC`, `IDLE`, `PS`, `ARP_FILTER`, `SSID` |
| `link_info_changed` | `BSSID`, `BEACON`, `ERP_SLOT`, `TXPOWER`, `CQM` |

::: notes
mac80211 does not have a callback for each parameter. It writes the new values into `vif->cfg` or `vif->bss_conf`, and calls the driver with a mask of what changed. The driver reads what it needs.

The split follows multi-link operation. What concerns the whole interface, such as the association or the power save mode, goes to `vif_cfg_changed`. What concerns one link, such as the BSSID or the beacon, goes to `link_info_changed`, with the link configuration as an argument. Exactly eight flags belong to the first group, listed in `BSS_CHANGED_VIF_CFG_FLAGS`.

`.bss_info_changed` is the older callback, which combines both. It is still available for drivers without multi-link support.

Two rules for drivers. Handle several bits in one call, since they are combined. And do not assume an order between bits of the same call: use the values, not the history.

A mistake that costs time: treating `BSS_CHANGED_ASSOC` as "connected". The bit says that the value changed. Read `vif->cfg.assoc`.
:::

## After a firmware crash, mac80211 replays its state

![D17. Hardware restart](../diagrams/D17-hardware-restart.mmd)

::: notes
The driver detects the crash and calls `ieee80211_restart_hw()`. This function can be called from any context: it stops the queues, sets a flag, and queues work. The kernel log shows "Hardware restart was requested".

`ieee80211_reconfig()` then rebuilds everything, in the order in which it would have been created. The source is a good checklist for driver authors, because it shows which state mac80211 knows and which it does not. The access point on the other side notices nothing if the restart is fast enough, and the user sees a pause.

The driver must be able to forget: when `.start` is called, it must behave as if no interface, station, or key had been added. Private data in `drv_priv` is **not** cleared. Drivers often keep a pointer to a firmware object there, which is now stale. This is the source of many crashes after a crash (Module 16).

If `.start` or `.add_interface` fails, mac80211 gives up: all interfaces are shut down by cfg80211.
:::

## A restart restores configuration, not sessions

| Restored | Lost or restarted |
|---|---|
| Interfaces, channel contexts | Block Ack sessions |
| Stations, from NOTEXIST to their state | Frames in the hardware queues |
| Keys, from the software copy | A running scan |
| Beacon, access point configuration | A channel switch: disconnect |
| Scheduled scan with one plan | Scheduled scan with several plans |

- The same code runs on resume from suspend

::: notes
Block Ack sessions are torn down because the hardware lost its counters, and the comment in the code calls it "really a workaround". The peers negotiate again, so throughput is low for a moment after the restart.

Keys come from the software copy. The transmit packet number needs attention: if the hardware generates it, the driver must restore a value that is higher than any value used before, otherwise packet numbers repeat, which breaks CCMP and GCMP. This is a real security requirement, and a good question in a driver review.

For a multi-link client, the restart begins with one active link, and enables the others at the end.

After an ordinary suspend, without wake on wireless, the client has been disconnected before. On resume, the same function brings the hardware up again, with less state to restore.

::: embedded
Trigger restarts in your tests: many drivers have a debugfs file for this purpose. A product that recovers in one second gets no support call.
:::
:::

## Who disconnected? The log tells

| Message from mac80211 | Origin |
|---|---|
| "deauthenticated from ... (Reason: ...)" | the access point |
| "deauthenticating from ... by local choice" | user space, by nl80211 |
| "Connection to AP ... lost" | monitoring |
| "Driver requested disconnection from AP" | driver or firmware |
| "disconnect from AP ... for new auth to ..." | user space chose another BSS |

- `iw event`: "disconnected (by AP)" or "(local request)"

::: notes
The first question for any disconnection is who decided it. The reason code comes second, and it is less reliable: access points use the same few codes for many causes, and some codes are generated locally.

Reason 4, "disassociated due to inactivity", is the usual example. mac80211 itself uses it when its probes get no answer. Then nothing was received from the access point. The number in the log looks like a verdict of the network, while it is a verdict of the client about silence.

Reason 3, "deauthenticated because sending station is leaving", is the usual reason for a request from wpa_supplicant.

An attacker can forge a deauthentication on a network without management frame protection. In the log it looks like the first line of the table. Many of them, in a regular rhythm, with a signal level that differs from that of the beacons, are the signs of an attack (Module 20).
:::

## Cleanup runs in an order that protects data

`ieee80211_set_disassoc()`:

1. carrier off, `synchronize_net()`: no new frame enters
2. drop what is queued
3. send the deauthentication, and wait until it is sent
4. remove the station and its keys
5. tell the driver: `BSS_CHANGED_ASSOC`, now 0
6. stop timers, cancel works, release the channel

::: notes
Each step depends on the one before. The deauthentication must be encrypted when management frames are protected, so it goes out before the key is removed. The station is removed before the driver learns about the disassociation, except if it set the flag `IEEE80211_VIF_REMOVE_AP_AFTER_DISASSOC`, for firmware that wants the opposite order.

Queued frames are dropped on purpose. The comment explains that insisting on them would delay the disconnection, and therefore roaming.

If the access point asked to stop transmitting before a channel switch, no frame is sent at all: silence is mandatory on a channel with radar.

After this function, `cfg80211_rx_mlme_mgmt()` or `cfg80211_tx_mlme_mgmt()` reports the frame to user space, even in the case where it was never transmitted. A deauthentication in `iw event` is therefore no proof that a frame was on the air. Only a capture is.
:::

## Source walk: mlme.c, sta_info.c, chan.c, scan.c, util.c

| Read | Question to answer |
|---|---|
| `ieee80211_sta_work()` | Which three deadlines does it check? |
| `ieee80211_rx_mgmt_auth()` | When is SAE complete? |
| `ieee80211_determine_chan_mode()` | What makes the loop terminate? |
| `_sta_info_move_state()` | Where can an error be returned? |
| `ieee80211_find_chanctx()` | When is a context not shared? |
| `ieee80211_scan_state_decision()` | When does a scan pause? |
| `ieee80211_reconfig()` | Why are access point stations added late? |

::: notes
Allow twenty-five minutes. `offchannel.c` and `key.c` complete the picture for those who finish early.

Suggested answers for the trainer. The three deadlines: authentication, association, connection probe. SAE is complete when transaction 2 is received while transaction 2 was expected, that is, when both confirms were exchanged. The loop terminates because the mode only decreases. Errors are possible only on the way up. A context is not shared if it is exclusive, if it is being replaced, or if the channel definitions are not compatible. A scan pauses when data is waiting or after 125 milliseconds away. The stations of an access point are added once it is beaconing again, as when they first joined; the comment says only "APs are now beaconing, add back stations".
:::

## Common mistakes

- Blaming the kernel for a refusal that came in a status code
- Reading reason 4 as a decision of the access point
- Assuming that the carrier means that data can flow
- Keeping firmware handles in `drv_priv` across a restart
- Sleeping for long in a callback: the wiphy mutex blocks everything
- Tuning `beacon_loss_count` to hide interference

::: notes
The third point deserves a word. `netif_carrier_on()` is called when the association succeeds. With WPA, wpa_supplicant keeps the *operational state* at "dormant" until the port is authorized, and network managers use that information. A script that looks only at the carrier starts DHCP too early.

Lab L07 follows (40 minutes). Participants record a WPA3 association with the tracepoints of cfg80211 and mac80211, and the debug log of wpa_supplicant, then merge them on one clock. The result is a table in which each line has an explanation. Compare it with the diagram D15.

Two difficulties come up often. The trace uses the monotonic clock and the daemon the wall clock, so an offset must be measured. And `drv_sta_state` prints numbers: 0 to 4 are the states of the diagram D16, in order.
:::

## Summary and review questions

mac80211 keeps the state, and the driver follows. Every change goes through the wiphy mutex, one step at a time.

1. Why are received management frames queued before they are processed?
2. Why can a client connect with a narrower channel than the access point offers?
3. Which transitions of a station can the driver refuse?
4. What happens after seven missed beacons?
5. How does Linux 7.3 treat an unprotected channel switch frame?
6. Which state survives a firmware restart, and which does not?
7. Why is the deauthentication sent before the key is removed?

::: notes
**Answers**

1. Reception runs in softirq context and cannot sleep, while the MLME needs the wiphy mutex.
2. The width can be reduced by regulatory rules, by the capabilities of the client, by conflicting operation elements, or by rates that it does not support.
3. Only those on the way up. On the way down, an error produces a warning and is ignored.
4. A CQM event is sent and the access point is probed. The disconnection comes only if the probes fail.
5. It stops transmitting if the frame asks for it, and waits for a beacon. It does not change the channel.
6. Interfaces, channel contexts, stations, keys, and beacons are restored. Block Ack sessions, queued frames, and running scans are not.
7. With protected management frames, the access point ignores a deauthentication that is not encrypted.
:::
