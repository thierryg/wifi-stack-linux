---
module: 21
title: Debugging and observability
part: VI
minutes: 105
slides: 20
labs: L20
kernel: 7.3
---

## Which evidence separates a radio, driver, protocol, or configuration problem?

After this module you can:

- go from a symptom to one layer in a few commands
- read events, logs, codes, debugfs, and tracepoints, and know which ones are stable
- line up an air capture with kernel and daemon timestamps
- run six playbooks, from "cannot see the AP" to "no traffic while associated"
- choose the few metrics a fleet should report

::: notes
"The Wi-Fi does not work" is a symptom, not a diagnosis. Five components can produce it: the air, the peer, the firmware, the kernel, and the daemon with its configuration. This module is about the evidence that eliminates four of them.

The rule for the whole session: *no change before evidence*. Changing a channel, a driver version, and a password at the same time may restore service, but it teaches nothing, and the fault returns in the field where nobody can look.

The commands and names shown are checked against Linux 7.3 and hostap 2.12.2. nl80211 and its events are stable UAPI. Tracepoints, debugfs files, and log messages are debug only: use them in an investigation, never as a product interface.
:::

## Each hypothesis must predict something you can check

1. **Symptom**: who, where, since when, how often
2. **Layer**: which component last behaved correctly?
3. **Evidence**: save state *before* restarting anything
4. **Hypothesis**: one sentence that can be false
5. **Test**: change one thing, predict the result, then look

::: pitfall
`ifdown`, `ifup` destroys the station entry, its counters, and its keys. Collect first.
:::

::: notes
Step 2 is the one people skip. Wi-Fi connection is a chain: probe, scan, authentication, association, handshake, address, traffic. Find the last link of the chain that worked. Everything before it is proven good, and the fault sits in the next one.

A good hypothesis predicts more than the symptom. "The password is wrong" predicts that association succeeds, that message 2 of the handshake is retried, and that the AP reports a possible mismatch. If the capture shows a rejected association instead, the hypothesis is dead, whatever the user says about the password.

Ask three questions that split the space quickly:

- Does another client work on the same AP? Then the AP and the channel are probably fine.
- Does this client work on another AP? Then its driver and firmware are probably fine.
- Did it ever work? Then compare versions and configuration first.

First collection, in one minute: `dmesg`, `iw dev`, `iw dev wlan0 link`, `iw dev wlan0 station dump`, `iw reg get`, `wpa_cli status`, and the daemon log.
:::

## Every layer has its own observation point

![D51. Observation points in the stack](../diagrams/D51-observation-points.mmd)

::: notes
The left column is the path of a request. The right column lists what you can read at each stage. Use the diagram as a bisection tool: observe the boundary in the middle first. If cfg80211 received the right command and mac80211 called the driver with the right arguments, the daemon and its configuration are cleared in one step.

Three boundaries matter most:

- *Daemon to kernel*: `cfg80211:rdev_*` events show each request with its arguments, and `rdev_return_int` shows the result.
- *mac80211 to driver*: `mac80211:drv_*` events show each callback, and `drv_return_int` the result.
- *Device to air*: only a second radio can tell what was really sent.

A FullMAC driver has no mac80211 layer. The middle row disappears, and the firmware log becomes more important (Module 16).

::: security
All of these tools need privileges, and most expose addresses, SSIDs, or worse. `wpa_supplicant -K` prints keys. Treat collected archives as confidential.
:::
:::

## Quick state: six commands locate the broken step

| Command | Read | What it proves |
|---|---|---|
| `rfkill list` | soft, hard block | the radio may transmit |
| `iw dev` | type, channel, txpower | the driver registered an interface |
| `iw reg get` | country, `PASSIVE-SCAN` | the channel may be used |
| `iw dev wlan0 link` | BSSID, freq, signal | associated, or not |
| `iw dev wlan0 station dump` | authorized, retries, failed | handshake done, link quality |
| `iw dev wlan0 survey dump` | active and busy time | how loaded the channel is |

::: notes
These commands only read, and use nl80211 (stable UAPI). Real output from the handbook lab (Linux 7.3.8, `results/stack-assoc.txt`), shortened:

    $ iw dev wlan1 station dump
    Station 02:00:00:00:00:00 (on wlan1)
    	inactive time:	68 ms
    	rx bytes:	3388
    	rx packets:	37
    [...]
    	tx retries:	0
    	tx failed:	0
    	beacon loss:	0
    [...]
    	authorized:	yes
    	authenticated:	yes
    	associated:	yes

`authorized` is the decisive line: `associated: yes` with `authorized: no` means that the 4-way handshake did not finish. `tx failed` counts frames that exhausted their retries. `beacon loss` counts beacon loss events, not lost beacons.

Counters are cumulative since association. Take two samples ten seconds apart and compare. For the survey, busy time divided by active time gives channel occupancy between the two samples; some drivers do not report it, and the missing lines are then normal.
:::

## Events tell the order of things

```sh
iw event -t                       # nl80211 events, with a time stamp
wpa_cli -i wlan0                  # daemon events, interactive
iwmon                             # decoded nl80211 messages (iwd project)
ip link add nlmon0 type nlmon     # raw netlink capture
ip link set nlmon0 up && tcpdump -i nlmon0 -w nl.pcap
```

- `iw event` shows what the kernel **announces**
- `iwmon` and `nlmon` also show what daemons **request**

::: notes
A connection seen with `iw event -t` in the handbook lab (`results/stack-assoc.txt`, Linux 7.3.8), shortened:

    1796838642.181382: wlan1 (phy #1): scan started
    [...]
    1796838645.916759: wlan1 (phy #1): auth 02:00:00:00:00:00 -> 02:00:00:00:01:00 status: 0: Successful
    1796838645.921520: wlan1 (phy #1): assoc 02:00:00:00:00:00 -> 02:00:00:00:01:00 status: 0: Successful
    1796838645.921533: wlan1 (phy #1): connected to 02:00:00:00:00:00
    [...]
    1796838645.932908: wlan1 (phy #1): ctrl. port TX status (cookie 2): acked

Read it as a timeline. The scan took 3.7 s and everything else 18 ms: to speed up this connection, work on the scan. The last line is the acknowledgment of the station's message 4.

`iwmon` works whatever daemon is running, because it listens on an nlmon interface. It is the best tool to compare two daemons that behave differently with the same AP. It can write its trace to a file with `-w`.

::: security
Netlink captures contain key material: `NL80211_CMD_NEW_KEY` carries the key itself. Keep them off shared servers.
:::
:::

## Codes name the culprit, if you know who sent them

| Code | Name in `ieee80211.h` | First suspect |
|---|---|---|
| status 17 | `AP_UNABLE_TO_HANDLE_NEW_STA` | AP full, or steering |
| status 30 | `ASSOC_REJECTED_TEMPORARILY` | AP still holds a protected session |
| status 43 | `INVALID_AKMP` | WPA2 and WPA3 settings differ |
| reason 4 | `DISASSOC_DUE_TO_INACTIVITY` | local: AP unreachable |
| reason 7 | `CLASS3_FRAME_FROM_NONASSOC_STA` | AP forgot the station |
| reason 15 | `4WAY_HANDSHAKE_TIMEOUT` | wrong key, or lost EAPOL |

- Status: answer to a request. Reason: why a link ended.

::: notes
The names are those of `enum ieee80211_statuscode` and `enum ieee80211_reasoncode`, without their `WLAN_STATUS_` and `WLAN_REASON_` prefixes. Appendix F lists the others.

First establish the *sender*. mac80211 prints `deauthenticated from <AP> (Reason: 7=...)` when the AP decided, and `deauthenticating from <AP> by local choice (Reason: 3=...)` when a local component did. wpa_supplicant adds `locally_generated=1` to `CTRL-EVENT-DISCONNECTED`. Reason 4 is the classic trap: mac80211 uses it itself when the AP stops answering, so it usually says nothing about inactivity.

Detailed messages are compiled out by default. `mlme_dbg()` needs `CONFIG_MAC80211_MLME_DEBUG`, whose help text says it is not for production, because some messages can be triggered remotely. With the option set, enable them:

    echo 'module mac80211 +p' > /sys/kernel/debug/dynamic_debug/control
    echo 'module cfg80211 +p' > /sys/kernel/debug/dynamic_debug/control
    dmesg -w -T

::: older
With `CONFIG_MAC80211_MESSAGE_TRACING`, the same messages also go to the `mac80211_msg` trace events, including debug messages that are not printed. They are then easy to interleave with other events.
:::
:::

## debugfs shows what mac80211 believes

Under `/sys/kernel/debug/ieee80211/phy0/` (*debug only*):

| Path | Content |
|---|---|
| `hwflags`, `queues` | driver capabilities, stop reasons per queue |
| `statistics/` | dropped, queued, and duplicate frame counts |
| `aqm`, `aql_txq_limit`, `aql_pending` | software queues and airtime limits |
| `keys/<n>/` | algorithm, `replays`, `icverrors`, `mic_failures` |
| `netdev:wlan0/` | `state`, `aid`, `beacon_timeout`, `active_links` |
| `netdev:wlan0/stations/<mac>/` | `flags`, `agg_status`, `aqm`, `airtime`, `aql` |

::: notes
The most useful file in an emergency is `queues`. Each line shows a hardware queue, a bit mask of stop reasons, and the number of pending frames:

    00: 0x00000000/0

A nonzero mask means that nothing leaves that queue. The bits follow `enum queue_stop_reason` in `ieee80211_i.h`: bit 0 driver, bit 1 power save, bit 2 channel switch, bit 6 off-channel. A queue that stays at bit 0 points to a driver or firmware that never finished its work.

For a station, `flags` shows `AUTH`, `ASSOC`, and `AUTHORIZED` as the kernel sees them, and `aqm` shows backlog and drops per TID. In `keys/`, a rising `replays` count means that frames arrive with old packet numbers.

The per-frame drop counters in `statistics/` require `CONFIG_MAC80211_DEBUG_COUNTERS`. Without it they are absent or stay at zero, which proves nothing.

::: security
The `keys/<n>/key` file returns the key in clear to root. It is one more reason to disable `CONFIG_MAC80211_DEBUGFS`, or debugfs as a whole, in a product (Module 20).
:::
:::

## Trace events record both sides of each boundary

```sh
trace-cmd record -e cfg80211 -e mac80211 -e mac80211_msg \
    -- sleep 20                    # reproduce the problem meanwhile
trace-cmd report | less
```

| Prefix | Direction |
|---|---|
| `cfg80211:rdev_*` | request from user space to cfg80211's driver |
| `cfg80211:cfg80211_*` | notification going up |
| `mac80211:drv_*` | mac80211 calls the driver |
| `mac80211:api_*` | the driver calls mac80211 |

::: notes
Add the driver's own trace system when there is one: `iwlwifi`, `ath10k`, `ath11k`, `ath12k`, `mt76`, `brcmfmac`. Their names come from the `TRACE_SYSTEM` line in each driver's trace header, and `trace-cmd list -s` shows what your kernel offers. Some are compile-time options, for example `CONFIG_ATH11K_TRACING`.

How to read a trace: filter on the events of the failing step, then look for a call without its return, or a return with an error. `drv_return_int` prints a negative errno. A `drv_sta_state` line prints numbers: 0 not existing, 1 none, 2 authenticated, 3 associated, 4 authorized (`enum ieee80211_sta_state`).

Real output, lab virtual machine, Linux 7.3.11, `-C mono`, shortened:

    kworker/u10:2-96 [001] 119.149118: mac80211_info: wlan1: deauthenticated from 02:00:00:00:00:00 (Reason: 2=PREV_AUTH_NOT_VALID)
    [...]
    kworker/u10:2-96 [001] 119.214557: drv_sta_state: phy1 vif:wlan1(2) sta:02:00:00:00:00:00 state: 4->3

Events that explain disconnections are few: `api_connection_loss`, `api_beacon_loss`, `cfg80211_rx_mlme_mgmt` (the peer sent it), `cfg80211_tx_mlme_mgmt` (we sent it), and `rdev_deauth` (the daemon asked).

For a rare fault, record in a ring and stop on the event. `trace-cmd start` with the default overwrite mode keeps the last seconds in memory; your trigger script runs `trace-cmd stop` and `trace-cmd extract`.

::: embedded
On a small device, stream the trace with `trace-cmd listen` on a workstation and `trace-cmd record -N` on the target. Use a wired link, not the Wi-Fi under test.
:::
:::

## bpftrace answers one precise question

```c
/* assoc-time.bt: time from authentication request to association, 7.3 */
tracepoint:cfg80211:rdev_auth { @t[args->ifindex] = nsecs; }

tracepoint:cfg80211:cfg80211_send_rx_assoc /@t[args->ifindex]/ {
	printf("%s assoc after %d ms\n", args->name,
	       (nsecs - @t[args->ifindex]) / 1000000);
}
tracepoint:mac80211:drv_sta_state {
	printf("%s sta state %d -> %d\n", args->wiphy_name,
	       args->old_state, args->new_state);
}
tracepoint:skb:kfree_skb /(args->reason >> 16) != 0/ {
	@drops[args->reason >> 16, args->reason & 0xffff] = count();
}
```

::: notes
Choose the tool by the question. trace-cmd answers "what happened?". bpftrace answers "how often?", "how long?", and "when this condition is true, what was the value?", with counting done in the kernel.

Run in the lab virtual machine (Linux 7.3.11, bpftrace 0.23.2), shortened:

    phy1 sta state 0 -> 1
    phy1 sta state 1 -> 2
    phy1 sta state 2 -> 3
    wlan1 assoc after 22 ms
    phy1 sta state 3 -> 4
    [...]
    @drops[1, 83]: 95

The last probe counts dropped packets by subsystem. The drop reason is a 32-bit number whose upper half identifies the subsystem, and mac80211 has its own list in `net/mac80211/drop.h`: `RX_DROP_U_REPLAY`, `RX_DROP_U_DECRYPT_FAIL`, `RX_DROP_U_UNPROTECTED`, `RX_DROP_U_PORT_CONTROL`, and about ninety others. In the output above, subsystem 1 is mac80211 and reason 83 is `RX_DROP_U_UNHANDLED_MGMT`, management frames that nobody consumed, which is normal. A drop with a name is worth an hour of reading code (Module 9 and Lab L09).

BTF gives access to structures without headers, so a `kprobe` or `fentry` probe can print a field of `struct ieee80211_sub_if_data`. Such scripts depend on the kernel version and on inlining. Prefer tracepoints, and record the kernel release next to each script.

::: pitfall
Do not attach to `ieee80211_tx_dequeue()` on a busy AP without a filter. It runs for every frame, and the probe changes the timing you want to measure.
:::
:::

## The capture must hear both sides, on the right width

- **Placement**: near the *weaker* transmitter, or two sniffers
- **Channel**: same primary channel, same or larger width
- **Capability**: a Wi-Fi 6 sniffer sees Wi-Fi 7 data as noise or nothing
- **Radiotap**: signal, rate, and TSF are what *the sniffer* measured

Blind spots:

- OFDMA: a sniffer decodes the resource units its firmware follows
- MLO: one radio hears one link; you need one per link
- Beamforming and high MCS: aimed at the client, not at you

::: notes
A capture proves presence, never absence. A frame that is missing may have been sent and not heard. Before concluding, look for indirect evidence: an ACK without its data frame, a jump in sequence numbers, or a Block Ack that covers frames you do not have.

    iw phy phy1 interface add mon0 type monitor
    ip link set mon0 up
    iw dev mon0 set freq 5180 80 5210
    tcpdump -i mon0 -w air.pcap

Control and management frames use low legacy rates, so they are easy to capture: authentication, association, and EAPOL problems can usually be solved with one modest sniffer. Data problems at high rates often cannot. In that case use the counters of the two ends, and the TX status.

A monitor interface on the device under test shows the *host's* view: with encapsulation offload, frames have no real 802.11 header, and transmitted frames appear before they go on the air (Module 8). It is useful, but it is not an air capture.

For encrypted traffic, Wireshark needs the PSK *and* the four EAPOL messages for WPA2. With SAE, OWE, or EAP, it needs the PMK of that session, which you can only get from your own test equipment.
:::

## Three clocks must be aligned before you compare

| Source | Clock |
|---|---|
| `dmesg`, trace default | time since boot, may drift from monotonic |
| `iw event -t`, `wpa_supplicant -t`, pcap | wall clock of each host |
| radiotap TSFT | microseconds, counter of the sniffer's radio |
| beacon timestamp | TSF of the AP |

```sh
trace-cmd record -C mono -e cfg80211 -e mac80211   # explicit clock
```

- Same event on two sides = offset. Use the authentication frame.

::: notes
Causality is the reason to align clocks. Did the station leave because the AP sent a deauthentication, or did the AP send it because the station had left? The order within one millisecond decides, and the files come from three machines.

Procedure:

1. Synchronize the hosts with NTP or PTP over a *wired* link, and note the remaining offset.
2. Find an event visible everywhere. The authentication request is ideal: it appears in the trace (`cfg80211_tx_mlme_mgmt` or `rdev_auth`), in the daemon log, and on the air.
3. Compute the offset, and check it with a second event at the end of the capture. If the two offsets differ, a clock drifts, and you need to interpolate.
4. Merge. `editcap -t <offset>` shifts a capture, and `mergecap` combines captures.

Within one BSS, the TSF is the best clock: the AP writes it in each beacon, and stations follow it. The sniffer's TSFT is a local counter that is not necessarily synchronized to the AP, but its *differences* are precise to about a microsecond, which is enough to see retries and backoff.

Expect a delay between an nl80211 event and the frame: a few milliseconds on a busy system is normal.
:::

## A firmware crash leaves a dump for five minutes

```sh
ls /sys/class/devcoredump/                      # devcd1 ...
cat /sys/class/devcoredump/devcd1/data > fw.bin
echo 1 > /sys/class/devcoredump/devcd1/data     # any write frees it
```

- Used by iwlwifi, ath10k, ath11k, ath12k, mt76, rtw88, rtw89, brcmfmac, mwifiex
- Symptom: queues stop, then interface recovers by itself
- `mac80211:api_restart_hw` marks each recovery

::: notes
Firmware is a black box that sometimes writes a letter before dying. The driver collects registers and memory and passes them to the devcoredump framework, which emits a uevent and deletes the dump after five minutes (`DEVCD_TIMEOUT` in `include/linux/devcoredump.h`), so capture it with a udev rule.

mac80211 then restarts the device: `ieee80211_restart_hw()` replays interfaces, stations, and keys. A user may see only a two-second gap. If you do not count these events in the field, you will report them as "random latency".

The dump is for the vendor, who alone has the symbols. Send it with the firmware version (`ethtool -i wlan0`), the kernel version, `dmesg`, and the last seconds of trace. Drivers also have a debug mask (`debug_mask` for ath10k, ath11k, and ath12k).

Test the path before you need it: ath11k provides a `simulate_fw_crash` debugfs file, and the mac80211 `reset` file triggers a restart without a crash.

::: security
A dump can contain keys and user frames. Encrypt it at rest, limit access, and tell the user. A system that must not expose them can write 1 to `/sys/class/devcoredump/disabled`.
:::
:::

## The last step that worked selects the playbook

![D50. Diagnostic decision tree](../diagrams/D50-diagnostic-decision-tree.mmd)

::: notes
Go through the questions in order. Each one is answered by a single command and tests the success of one step of the connection chain. Stop at the first "no".

- *Interface present?* If not, this is a bring-up problem: enumeration, firmware file, or probe error (Module 23).
- *BSS in the scan results?* Use `iw dev wlan0 scan dump`, which reads the cache without a new scan.
- *Status 0?* `iw event -t`, or `dmesg`.
- *Authorized?* `iw dev wlan0 station dump`.
- *Does the link stay up?* Compare `connected time` with the complaint, and check whether the BSSID changes.

The six playbooks that follow use the same shape: what to run, what each result means, and what to do next. They are written for a station on mac80211. For the AP side, replace the station's commands with `hostapd_cli all_sta` and `iw dev wlan0 station dump`, and keep the same questions.

Lab L20 injects six faults. Resist the temptation to read its scripts: use the tree.
:::

## Playbooks 1 and 2: cannot see the AP, cannot associate

| Check | If it fails |
|---|---|
| **1a** `rfkill list`; `iw phy` lists the channel as usable | blocked radio, missing band, `disabled` |
| **1b** `iw reg get`: rule covers the channel | wrong country, no `regulatory.db` |
| **1c** `iw dev wlan0 scan freq 5500 flush` | passive scan, DFS, hidden SSID, 6 GHz |
| **2a** `dmesg`: "timed out" or "denied"? | no answer: radio. Denied: read the code |
| **2b** compare RSN of the AP with `wpa_cli status` | AKM, cipher, or PMF mismatch |
| **2c** `CTRL-EVENT-SSID-TEMP-DISABLED` | the daemon is waiting, not the radio |

::: notes
**Playbook 1. The AP is not in the scan results**

1. `rfkill list`. A hard block is a switch or a GPIO; software cannot clear it.
2. `iw phy phy0 channels`. If the channel is `disabled`, the cause is regulatory data or `ieee80211-freq-limit`. If it says `No IR`, the scan is passive there, and a short dwell time may miss the beacon.
3. `iw reg get`, and `dmesg | grep regulatory`. "failed to load regulatory.db" leaves the world domain active.
4. Scan that single frequency with `flush`. If it appears now, the full scan was too short or was interrupted.
5. 6 GHz: stations find APs through the reduced neighbor report of a 2.4 or 5 GHz BSS, or on preferred scanning channels. Check that the AP sends the report.
6. Capture on the channel. *Beacons on the air but not in the scan*: receive problem, antenna or driver. *No beacons*: the AP is waiting for its DFS check, or is off.

**Playbook 2. The AP is visible, association fails**

1. `dmesg`. mac80211 tries three times: `send auth to ... (try 1/3)`. "timed out" means no answer; "denied authentication (status N)" or "denied association (code=N)" is a decision of the AP.
2. *No answer*: look at the capture. Request absent: the driver did not send it. Request repeated without ACK: the AP does not hear you (power, distance, wrong channel width). ACK but no response: the AP ignores you (access list, overload).
3. *Status 43, 42, 41*: AKM, pairwise, or group cipher mismatch. Compare the RSN element with the network block. Status 31 is a management frame protection mismatch.
4. *SAE*: a wrong password fails here, in the confirm message, not in the 4-way handshake. Status 76 asks for an anti-clogging token and is normal.
5. *Status 30*: the AP gives a comeback time, and mac80211 logs it. Wait for it.
6. *Status 17*: capacity or band steering; look at the AP's log.
:::

## Playbooks 3 and 4: handshake timeout, random disconnection

| Check | Meaning |
|---|---|
| **3a** messages 1 and 2 repeat | the AP rejects message 2: wrong PSK |
| **3b** message 1 repeats alone | station does not receive, or daemon is absent |
| **3c** message 3 repeats | message 4 lost, or blocked by key installation |
| **4a** "by local choice" or "from"? | who ended the link |
| **4b** reason 4, `beacon loss` rises | AP out of reach, power save, coexistence |
| **4c** exact period between drops | a timer: rekey, DHCP lease, session limit |

::: notes
**Playbook 3. 4-way handshake timeout**

1. Confirm the stage: `associated: yes`, `authorized: no`, then reason 15 or 2.
2. Count EAPOL messages on both sides: `tshark -r air.pcap -Y eapol -T fields -e frame.time_epoch -e wlan.sa -e wlan_rsna_eapol.keydes.msgnr`.
3. *1, 2, 1, 2*: the AP cannot verify the integrity code of message 2, so the PMKs differ. hostapd reports `AP-STA-POSSIBLE-PSK-MISMATCH`, and wpa_supplicant "pre-shared key may be incorrect". Check the passphrase, its quoting, and the SSID, which is part of the key derivation.
4. *1, 1, 1*: check that wpa_supplicant runs on this interface, and that nothing filters EtherType 0x888e.
5. *3, 3, 3*: the station received message 3 but its answer is lost, or was sent encrypted too early. Look at `ctrl. port TX status` in `iw event`.
6. *Element mismatch*: reason 17 means that the RSN element in message 3 differs from the beacon. Suspect an AP configuration change, or an attack (Module 19).

**Playbook 4. Random disconnection**

1. Find the sender and the code (slide "Codes name the culprit").
2. *Local, reason 4*: mac80211 lost contact. By default, 7 missed beacons start a probe, and the link is dropped when no answer comes. Check `signal`, then the survey. Then test with `iw dev wlan0 set power_save off`: if it cures the fault, suspect missed DTIM or clock accuracy (Module 13).
3. *From the AP, reason 7 or 6*: the AP restarted or expired the station.
4. *From the AP, reason 34 or 3*: low ACK count, or steering. Compare with the AP's log.
5. *Regular period*: compare with `wpa_group_rekey`, the RADIUS session timeout, and DHCP.
6. *`api_restart_hw` just before*: firmware crash; collect the dump.
7. *Burst of deauthentications with odd sequence numbers or signal*: suspect spoofing. Require management frame protection.
:::

## Playbooks 5 and 6: roaming loop, no traffic

| Check | Meaning |
|---|---|
| **5a** log the BSSID, signal, and time of each roam | alternates between two APs? |
| **5b** who decides: daemon, firmware, or AP? | three policies can fight |
| **5c** cost of one roam | full EAP, cached PMK, or FT |
| **6a** `ip addr`, `ip route`, `ip neigh` | address or ARP problem |
| **6b** counters move in `station dump`? | locate TX or RX side |
| **6c** `queues`, `aqm`, `kfree_skb` | stopped queue, backlog, drop |

::: notes
**Playbook 5. Roaming loop**

1. Record events for ten minutes: `wpa_cli` shows `CTRL-EVENT-CONNECTED`, `CTRL-EVENT-DO-ROAM`, and `CTRL-EVENT-SKIP-ROAM`, whose arguments compare the two BSSs.
2. Find who decides. *Daemon*: bgscan and signal rules. *Firmware*: a driver that roams itself reports it with `NL80211_CMD_ROAM`, without a preceding `rdev_auth`. *AP*: a BSS transition request precedes the move.
3. If two APs alternate with similar signals, the threshold is too tight for the noise of the measurement. In `bgscan="simple:30:-65:300"`, the fields are the short interval, the signal threshold, and the long interval. Lower the threshold.
4. If the AP pushes a client away and the client returns, fix the policy of the AP. If the BSSs belong to two controllers, look for contradictory steering.
5. Measure the cost: time from `rdev_auth` to authorized. Above 100 ms on an EAP network, FT or PMK caching is probably not working (Module 18).

**Playbook 6. Associated, no traffic**

1. Check the IP layer first: address, route, DNS. A static address test separates DHCP from Wi-Fi.
2. `ping` the gateway while watching `station dump`. *TX packets do not rise*: the frame is stopped in the host. *TX rises, `tx failed` rises*: the peer does not acknowledge. *TX good, RX still*: the AP or the network behind it.
3. Host side: `queues` for a stop mask, the station's `aqm` for a backlog, then `kfree_skb` for a drop reason. `RX_DROP_U_REPLAY` or `RX_DROP_U_DECRYPT_FAIL` after a rekey points to a key problem.
4. *Unicast works, ARP or multicast does not*: wrong group key, DTIM problem, or a filter. Add a static neighbor entry to confirm.
5. *Clients reach the Internet but not each other*: client isolation, which is a configuration, not a fault.
6. *Large packets fail, small ones pass*: MTU, or A-MSDU handling. `ping -s 1472 -M do` shows it.
7. Still nothing: compare the air with the host, one ping, both sides. The place where it disappears is the answer.
:::

## A fleet should report counters, not captures

| Metric | Source | Why |
|---|---|---|
| connect time, by phase | nl80211 events | user experience |
| disconnections, by reason and origin | nl80211, daemon | first alarm after a release |
| signal, retry, failed ratio | `GET_STATION` | radio quality |
| channel busy time | `GET_SURVEY` | neighborhood, not device |
| firmware restarts | uevent, driver log | regressions |
| versions | build ID | makes the rest usable |

- Histograms per hour, not raw events

::: notes
A device in the field cannot run tcpdump for you. Decide before shipment what it reports. All metrics in the table come from stable interfaces, except the restart count: nl80211 has no generic event for a mac80211 restart, so take it from the devcoredump uevent or the driver.

*Privacy.* A BSSID is a location: public databases map access points to coordinates. A client's MAC address identifies a person's device, and an SSID may contain a name. In the EU, treat all three as personal data. Do not send them. If you must correlate, use a keyed hash with a key that rotates, and keep the key on the device. Document the purpose and offer an opt-out, which the Cyber Resilience Act also asks for in security-related logging (Module 23).

*Volume.* One raw event is about 200 bytes. A flapping device may produce one per second, or 17 MB per day. Aggregate on the device: counters by reason, and histograms of signal with 5 dB steps. A daily record then fits in about 2 KB.

*Use.* Compare distributions between software versions, not averages. A release that doubles the disconnections of 2% of the devices does not move the mean.

Keep a local ring buffer with the detail, readable by support with the user's consent.
:::

## Source walk: where the evidence is produced

| Read | Question to answer |
|---|---|
| `ieee80211_sta_connection_lost()`, `mlme.c` | Which reason code does it use? |
| `ieee80211_beacon_connection_loss_work()` | Which three cases does it separate? |
| `ieee80211_mgd_probe_ap_send()` | Null data frame or probe request? |
| `net/mac80211/drop.h` | Which drops concern protection? |
| `queues_read()`, `debugfs.c` | What does each column mean? |
| `net/wireless/trace.h`, `rdev_return_int` | How do you find a failed request? |
| `ieee80211_get_reason_code_string()` | What is printed for an unknown code? |

::: notes
Allow fifteen minutes, in pairs. The aim is to connect a message seen in the log with the line that wrote it. `git grep` on a fragment of the message, without the variable part, is the fastest way into a code base this size.

Answers worth sharing: the connection-loss work separates a loss reported by the driver, a disconnection requested by the driver, and a plain beacon loss that only starts a probe. The probe depends on the `REPORTS_TX_ACK_STATUS` hardware flag: a device that reports acknowledgments sends a null data frame, and waits for the ACK. Otherwise mac80211 sends a probe request and waits for the response. That difference is visible in a capture, and tells you which driver type you are looking at.

The four thresholds are module parameters of mac80211: `beacon_loss_count` (7), `probe_wait_ms` (500), `max_nullfunc_tries` (2), and `max_probe_tries` (5). They help to test a hypothesis. They are not a fix.
:::

## Common mistakes

- Restarting the interface before saving the state
- Trusting a capture for what it does *not* show
- Reading reason 4 as "the station was idle"
- Blaming the radio when the daemon has disabled the network
- Comparing timestamps of two unsynchronized hosts
- Changing three settings at once, then keeping all three
- Building a product feature on debugfs or a tracepoint

::: notes
Ask for examples: most participants have a story for the second and fourth points. The fourth deserves emphasis. After a few failures, wpa_supplicant disables a network for a growing period and emits `CTRL-EVENT-SSID-TEMP-DISABLED` with the number of failures, the duration, and a reason such as `WRONG_KEY`. During that time there is no radio activity at all, and people replace antennas.

Lab L20 follows (50 minutes). Six faults are injected in the simulated testbed, one at a time. For each one, participants write the layer, the root cause, and *the line of evidence that proves it*. The check verifies the diagnosis and requires the evidence. Suggest five minutes per fault with the decision tree, then a comparison between groups: different routes to the same conclusion are the interesting part.
:::

## Summary and review questions

Find the last step that worked, observe the boundary after it, and prove one hypothesis at a time.

1. `associated: yes`, `authorized: no`. Which phase failed?
2. Who generates reason 4 most often, and what does it mean there?
3. Messages 1 and 2 of the handshake alternate. Why?
4. Which trace events show that the *daemon* requested a disconnection?
5. Why can a single-radio sniffer mislead you on an MLO link?
6. Why should a fleet not report BSSIDs?

::: notes
**Answers**

1. The 4-way handshake, or the 802.1X exchange before it. Authentication and association succeeded, but the port is not open.
2. The local mac80211, when beacons and probes stay unanswered. It means "AP unreachable", not "user inactive".
3. The AP cannot verify the integrity code of message 2 because the two sides derived different keys, usually from a different passphrase. It sends message 1 again until it gives up with reason 15.
4. `cfg80211:rdev_deauth`, `cfg80211:rdev_disassoc`, or `cfg80211:rdev_disconnect`. If the AP decided, `cfg80211_rx_mlme_mgmt` appears instead.
5. It hears one link only. Frames, retransmissions, and Block Acks that use the other link seem lost, although the connection is healthy.
6. A BSSID can be converted to a position with public databases, so it is location data about the user. Aggregated counters answer the engineering question without it.
:::
