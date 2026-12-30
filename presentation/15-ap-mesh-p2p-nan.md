---
module: 15
title: AP, mesh, P2P, and Wi-Fi Aware
part: III
minutes: 60
slides: 14
labs: L14
kernel: 7.3
---

## What changes when Linux is not a simple station?

After this module you can:

- name who builds, updates, and sends a beacon
- place client isolation, VLANs, and bridging in the right layer
- follow a mesh path discovery in a capture
- describe the state of Wi-Fi Aware (NAN) in the kernel, release by release
- read an interface combination and predict what a single radio allows

::: notes
A station follows. It takes its channel, its timing, and its security parameters from the access point (AP). In every other role, Linux makes some of these decisions itself, and the responsibility moves to user space: `hostapd` for an AP, `wpa_supplicant` for mesh, Wi-Fi Direct, and NAN.

The kernel's view is an *interface type* on a *wiphy*. The same mac80211 code serves all types: queues, keys, aggregation, and rate control do not change. What changes is who owns the beacon, who admits a peer, and how a frame finds its next hop.

Keep one question in mind for each mode: what does this mode ask of the radio at the same time as the others? The last content slide answers it, and it is the one that decides whether a product concept is possible.
:::

## The daemon writes the beacon, the kernel keeps it current

![D34. AP start and first client](../diagrams/D34-ap-start-first-client.mmd)

::: notes
`hostapd` builds the beacon in two parts, *head* and *tail*. mac80211 inserts the traffic indication map between them, because it changes at each beacon. `ieee80211_start_ap()` reserves the channel context, stores the beacon, copies the control port settings, and calls the driver. It returns `-EALREADY` if a beacon already exists.

Then a driver pulls the beacon in one of two ways. Simple hardware asks for a complete frame at each interval with `ieee80211_beacon_get_tim()`. Offloading firmware takes a template once with `ieee80211_beacon_get_template()`, and again when mac80211 signals `BSS_CHANGED_BEACON`. A channel switch adds a countdown in the beacon: `ieee80211_beacon_update_cntdwn()`, or the firmware, decrements it.

The station table is shared. mac80211 has a `sta_info`, `hostapd` has its own `struct sta_info` with the protocol state. In the diagram, the kernel entry exists before association completes, which is what `NL80211_FEATURE_FULL_AP_CLIENT_STATE` enables. Data passes only after the `AUTHORIZED` flag. Compare `iw dev wlan0 station dump` with `hostapd_cli all_sta` when they seem to disagree.
:::

## One radio, many networks

| Need | hostapd | Kernel object |
|---|---|---|
| Several SSIDs | `bss=wlan0_1` | one AP interface each |
| Fewer beacons | `mbssid=1` | `cfg80211_mbssid_config` |
| VLAN per user | `dynamic_vlan=1` | `NL80211_IFTYPE_AP_VLAN` |
| One netdev per client | `per_sta_vif=1` | `NL80211_IFTYPE_AP_VLAN` |
| Block client to client | `ap_isolate=1` | flag `DONT_BRIDGE_PACKETS` |

::: security
`ap_isolate` stops relaying inside one BSS. It does not filter the bridge.
:::

::: notes
Each SSID with its own beacon costs airtime at the lowest basic rate. Multiple BSSID (MBSSID) puts the other networks in the beacon of one *transmitting* BSS. The enhanced variant (EMA) spreads them over several beacons. The 6 GHz band uses it widely. The limit of the device is in `wiphy->mbssid_max_interfaces`.

An `AP_VLAN` interface has no beacon. It shares the BSS of its AP and gives a group of stations their own netdev and their own group key. This is what separates broadcast traffic: with one group key, a member can decrypt, and forge, group frames of all others.

Client isolation deserves precision. Without the flag `IEEE80211_SDATA_DONT_BRIDGE_PACKETS`, mac80211 relays a frame from one client to another itself, in the receive path, without passing it to the bridge or to the firewall. `ap_isolate=1` stops this. Two clients can still reach each other through the bridge, the router, or another AP. Complete isolation needs three layers: `ap_isolate`, bridge port isolation (`bridge link set dev wlan0 isolated on`), and firewall rules at the gateway. Module 20 covers published bypasses.
:::

## Bridging works for an AP, not for a plain station

- A 3-address frame from a station has no room for a fourth address, so the hosts behind it are lost
- **4-address mode** (WDS): `iw dev wlan0 set 4addr on`, with `wds_sta=1` in hostapd
- **Proxy ARP**: `proxy_arp=1`, the AP answers for its sleeping clients
- **Flow offload**: `.ndo_fill_forward_path` tells the bypass engine how to reach a station

::: notes
An AP is a natural bridge port: it has the source and the destination in each frame. A station is not. Its uplink frame carries receiver, transmitter, and final destination; the transmitter is also the source. The AP would drop another source address, and answers would never come back. For this reason, the kernel refuses to add a station interface to a bridge unless `use_4addr` is set.

4-address mode is a Linux convention for this use, and not all APs accept it. `hostapd` creates an `AP_VLAN` interface for each such client. When only one side is configured, mac80211 drops the frames and records `RX_DROP_U_UNEXPECTED_STA_4ADDR` or `RX_DROP_U_UNEXPECTED_VLAN_4ADDR`.

Router platforms add hardware flow offload. netfilter's flow table asks each device on the path for the next hop. `ieee80211_netdev_fill_forward_path()` forwards the question to the driver, and the packet engine then sends established flows directly to the radio. In 7.3 the MediaTek `mt76` family uses it. Consequence for debugging: offloaded packets are invisible to `tcpdump` and to most counters. Turn the offload off before you conclude that packets are missing.
:::

## 802.11s: every node forwards

- **Peering** with each neighbor: `plink` states from `LISTEN` to `ESTAB`, in the kernel or in `wpa_supplicant`
- **Security**: SAE authenticates, AMPE protects the peering and the group keys
- **Path selection**: HWMP, reactive, with the airtime link metric
- **Gateway**: a mesh portal bridges and answers for addresses outside the mesh

```text
$ iw dev mesh0 station dump                 (Linux 7.3.8 lab, shortened)
	[...]
	expected throughput:	11.273Mbps
	[...]
	mesh plink:	ESTAB
	mesh airtime link metric: 4819
```

::: notes
A mesh has no AP. Each node beacons, and two nodes with the same mesh ID and configuration open a *peer link*. The kernel can do it alone for an open mesh. With security, `wpa_supplicant` runs simultaneous authentication of equals (SAE), then the authenticated mesh peering exchange (AMPE), and asks for this split with the `NL80211_MESH_SETUP_USERSPACE_*` attributes.

Data frames carry up to six addresses: next hop, transmitter, mesh source and destination, and the two proxied hosts outside the mesh. `ieee80211_rx_mesh_data()` decreases the time to live (31 by default), discards duplicates, and forwards. This happens in mac80211, below the IP stack: routing tools do not see it.

::: security
Mesh security is hop by hop. A forwarding node sees the plaintext, so one compromised node reads what it relays. hostap 2.12 also corrects missing bounds checks in the AMPE parser: update mesh products.
:::

`batman-adv` is the common alternative for path selection. It runs above mesh interfaces with `mesh_fwding=0`, and works over Ethernet links too.
:::

## HWMP finds a path when a frame needs one

![D35. Mesh path discovery with HWMP](../diagrams/D35-mesh-path-discovery.mmd)

::: notes
The Hybrid Wireless Mesh Protocol (HWMP) floods a path request (PREQ). Each relay adds the cost of the link by which it received the request, and stores a path back to the originator. The target answers with a unicast path reply (PREP), which builds the forward path on its way back.

`airtime_link_metric_get()` estimates the time to send a test frame of 8192 bits, from the rate and the failure average. Lower is better. A link with a failure average above 95% gets the worst possible metric.

`mesh_path_timer()` repeats an unanswered request with a doubled timeout, up to `dot11MeshHWMPmaxPREQretries` (4 by default). Afterwards the queued frames go to known gates, or are dropped. The hold queue has 10 frames: a burst toward a new destination loses packets, which is a normal observation, not a driver fault.

An active path expires after 5000 TU (about 5 seconds), and is refreshed before that when it is in use. If a link breaks, a path error (PERR) removes the path upstream. Observe with `iw dev mesh0 mpath dump`: next hop, metric, and flags.
:::

## Wi-Fi Direct: a negotiation, then an ordinary AP

1. **Discovery**: devices alternate between listening and searching on channels 1, 6, and 11
2. **Group owner negotiation**: three action frames, intent from 0 to 15
3. **Group formation**: provisioning (WPS), then a normal WPA2 or WPA3 connection
4. **Operation**: the owner (`P2P-GO`) is an AP, the client (`P2P-client`) is a station

`P2P-device`: an address without a netdev, for discovery

::: notes
Nearly all of the peer-to-peer (P2P) protocol is in `wpa_supplicant`. The kernel provides three services: transmit and receive action frames (`NL80211_CMD_FRAME`), stay on a channel for some time (`NL80211_CMD_REMAIN_ON_CHANNEL`), and the AP and station modes with a flag that says "this is P2P". The flag enables the notice of absence attribute, by which a battery-powered group owner announces when it sleeps.

The `P2P-device` type is a *wdev* without a netdev. `ip link` does not show it, and `iw dev` prints "Unnamed/non-netdev interface". A script that enumerates `/sys/class/net` therefore misses it.

::: security
P2P adds parsers that are reachable before authentication, and WPS. A device that does not need it should build `wpa_supplicant` without `CONFIG_P2P`, or set `p2p_disabled=1`.
:::

hostap 2.12 adds Wi-Fi Direct R2, which adds pairing through pre-association security negotiation (PASN).
:::

## Wi-Fi Aware: devices that wake together

- Devices form a **cluster** and elect a master that keeps the time
- **Discovery window**: 16 TU every 512 TU, on channel 6, plus 5 GHz
- **Publish and subscribe** by service name, without connection or AP
- **Data path** (NDP): agreed time slots, one netdev per data interface

| Interface | Role | Netdev |
|---|---|---|
| `NL80211_IFTYPE_NAN` | cluster, discovery, management | no |
| `NL80211_IFTYPE_NAN_DATA` | data path | yes |

::: notes
Neighbor Awareness Networking (NAN) is the protocol, Wi-Fi Aware the certification name. All devices of a cluster are awake in the same short window and can sleep the rest of the time. A service is a hashed name; a subscriber that hears a match can ask for more or open a data path.

On the data path, the two devices exchange an availability schedule. The kernel represents it with 32 slots of 16 TU (`CFG80211_NAN_SCHED_NUM_TIME_SLOTS`): for each slot, a channel or nothing. `include/net/cfg80211.h` documents the order of the operations: start NAN, set the local schedule, add the peer's management station, give its schedule, then add the station on the data interface. The data interface can only be brought up when NAN runs.

The timing on the slide is what `mac80211_hwsim` implements in `mac80211_hwsim_nan.c`, a good place to see the protocol without proprietary firmware.

::: security
Discovery discloses service names, as hashes, and an address to everybody nearby. Randomize the management address, and authenticate the data path.
:::
:::

## NAN in the kernel is recent: check your release

| Release | What user space gained |
|---|---|
| 6.1 and before | NAN interface; start, stop, publish and subscribe functions in firmware |
| 6.18 | configuration, capabilities, next window and cluster events, discovery engine in user space |
| 7.1 | data interfaces, local and peer schedules, channel evacuation |
| 7.2 | mac80211 cluster and evacuation helpers |
| 7.4 | non-evacuable channels, instant communication |

Drivers in 7.4: `iwlwifi` (mld), `mt7925`, `mac80211_hwsim`

::: notes
The table comes from comparing `nl80211.h`, `cfg80211.h`, and `mac80211.h` of each release. Release 7.3 added no NAN command.

There are two models. In the first, `NL80211_CMD_ADD_NAN_FUNCTION` gives a service to the firmware, which reports matches. In the second, announced by `WIPHY_NAN_FLAGS_USERSPACE_DE`, the firmware only keeps the cluster and the windows. User space builds the discovery frames itself, sends them with `NL80211_CMD_FRAME`, and is told about the next window by `NL80211_CMD_NAN_NEXT_DW_NOTIFICATION`.

::: older
`NL80211_CMD_NAN_SET_NON_EVAC_CHANNELS` is not in 7.3, but is in 7.3.11: it was backported to the stable branch. Test the capability on the running kernel, not the version number.
:::

On the user-space side, hostap 2.12 has a synchronized NAN implementation (`CONFIG_NAN`) and unsynchronized service discovery (`CONFIG_NAN_USD`). Both are commented out in the default `wpa_supplicant` configuration. A product on 6.12 LTS has the first model only: plan a vendor stack or a newer kernel.
:::

## Ranging, and the modes you meet less often

| Mode | Use | State in Linux 7.3 |
|---|---|---|
| Peer measurement (FTM) | distance by time of flight | `iwlwifi`, `mac80211_hwsim`; responder flag for APs |
| TDLS | direct link between two stations of one AP | needs `.tdls_mgmt`, `.tdls_oper` |
| IBSS | ad hoc, without AP | maintained, not extended |
| OCB (802.11p) | vehicles, no association | 5 and 10 MHz, few drivers |
| S1G (802.11ah) | sub-1 GHz, long range | `mm81x` driver |

::: notes
Fine timing measurement (FTM) computes the round-trip time of frames with hardware timestamps. `NL80211_CMD_PEER_MEASUREMENT_START` takes a list of peers and returns results as they come. Accuracy depends on bandwidth and on antenna calibration, and a single measurement means little: use the variance field.

::: security
Classic FTM is not authenticated, so a distance is not a proof of proximity. Do not open a door with it. The secure version (802.11az) protects the exchange and the waveform; check that both chips implement it.
:::

Tunneled Direct Link Setup (TDLS) sends its setup frames through the AP, then data goes directly. It saves airtime and complicates monitoring, because the frames no longer pass through the AP. Many managed networks prohibit it.

IBSS survives for test setups and old products. For something new, choose mesh or NAN. In the lab, the join of a 10 MHz OCB channel at 5900 MHz failed with "invalid channel definition" under the world domain: outside a suitable regulatory domain, the channel does not exist.
:::

## AP and station together: one channel for all

```text
$ iw phy                                    (mac80211_hwsim, 7.3.8, shortened)
 * #{ IBSS } <= 1, #{ managed, AP, mesh point, P2P-client, P2P-GO } <= 2048,
   #{ P2P-device } <= 1, total <= 2050, #channels <= 1, [...]
```

- `#channels <= 1`: every interface follows the station's channel
- The station roams, so the AP must switch and take its clients along
- `#channels <= 2` on one radio means time sharing, not two radios

::: notes
`struct ieee80211_iface_combination` describes what a device allows: how many interfaces of each type, how many different channels, and whether radar detection is possible at the same time. `cfg80211_check_combinations()` rejects the rest, typically with `-EBUSY` when the interface is brought up or the AP is started.

Consider the usual embedded case, a setup AP next to a station. The station joins the customer's network on channel 36. The AP was on channel 1. With one channel, the AP must move, and the phone used for setup loses its connection exactly when it waits for the result. Design for it: use a channel switch announcement, start the AP on the target channel after a scan, or make the application tolerate the gap.

With DFS the situation is worse. A station may use a radar channel under the control of its AP; your AP on the same channel has its own obligations.

With two channels on one radio, each side is absent part of the time. Throughput is divided, and latency gains tens of milliseconds. Real simultaneous operation needs two radios. Since 6.11, a wiphy can describe several of them with `struct wiphy_radio`, with combinations per radio.
:::

## Source walk: cfg.c, mesh_hwmp.c, nan.c

| Read | Question to answer |
|---|---|
| `ieee80211_start_ap()`, `cfg.c` | What is undone when the driver fails? |
| `ieee80211_beacon_get_ap()`, `tx.c` | Where does the TIM go? |
| `mesh_nexthop_resolve()`, `mesh_hwmp.c` | Which frames skip the lookup? |
| `hwmp_preq_frame_process()` | When may a relay answer for the target? |
| `net/mac80211/nan.c` | What does a schedule change do to a peer? |
| `cfg80211_iter_combinations()` | Which limit is checked first? |

::: notes
Allow fifteen minutes. In `ieee80211_start_ap()`, follow the error path from the bottom to the top. It lists everything that the function did, in reverse order, and is a quick way to learn its side effects.

`mesh_hwmp.c` is one of the few places in mac80211 where a complete protocol is in the kernel, with its timers and its tables. Compare it with P2P, where the kernel only provides primitives. The reason is historical and practical: path selection is on the data path, and must work without a daemon.

`nan.c` has fewer than 900 lines and is recent. Read the documentation section on NAN in `include/net/cfg80211.h` first, because the function names assume its vocabulary.
:::

## Common mistakes

- Adding a station interface to a bridge without 4-address mode
- Relying on `ap_isolate` as the only separation between clients
- Designing AP plus station without a plan for the channel change
- Running HWMP and `batman-adv` forwarding at the same time
- Assuming that a NAN interface means a NAN data path
- Leaving P2P enabled in a product that never uses it

::: notes
The fourth mistake is hard to see. With `mesh_fwding=1`, mac80211 already hides several hops from `batman-adv`, which then measures links that are in fact paths. Both protocols react to the same loss, one after the other. Set `mesh_fwding=0` so that each neighbor is one real hop.

For the third, write the scenario in the test plan: station connected, AP serving a client, the network's AP changes its channel. Measure the interruption for the client of your AP.

Lab L14 follows this slide (20 minutes, simulated testbed). Three nodes have good links through the middle one and a weak direct link between the ends. You observe the peer links, generate traffic with `ping`, and read the next hop in `mpath dump`. Then you remove the middle node and watch the path move to the weak link.
:::

## Summary and review questions

User space decides the role; the kernel keeps time, forwards, and enforces the limits of the radio.

1. Which part of the beacon does mac80211 add, and why?
2. Why can a station not be a normal bridge port?
3. What does a relay do when it receives a PREQ?
4. Which release added NAN data interfaces?
5. A setup AP disappears when the station connects. Why?
6. What does `ap_isolate=1` not block?

::: notes
**Answers**

1. The traffic indication map, between head and tail, because it depends on the sleeping stations at each beacon.
2. A 3-address frame has no place for the address of a host behind the station. The kernel refuses unless 4-address mode is on.
3. It updates the path to the originator, adds the metric of the incoming link, and forwards the request. It can answer in place of the target if it has an active path and the request permits it.
4. Linux 7.1, with `NL80211_IFTYPE_NAN_DATA` and the schedule commands.
5. The device allows one channel, and the AP had to follow the station, or was stopped.
6. Traffic between clients that passes through the bridge, a router, or another AP.
:::
