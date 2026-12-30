---
module: 20
title: Attack surface and hardening
part: V
minutes: 105
slides: 22
labs: L19
kernel: 7.3
---

## What can a stranger in radio range reach?

After this module you can:

- draw the trust boundaries of a Wi-Fi device and list what is parsed at each
- explain ten years of Wi-Fi vulnerabilities by their root cause
- harden kernel, daemon, and configuration, and prove the effect
- follow vulnerabilities through the life of a product

::: notes
A Wi-Fi receiver processes frames from anyone, at any time, without a connection. No firewall sits in front of it. Before authentication, a frame goes through firmware, a kernel parser, and often a daemon that runs with high privileges. This module maps that path, studies real failures along it, and then reduces it.

Each case study follows the same plan: root cause, conditions, versions, fix, and what it teaches. The identifiers and versions were checked in the primary advisories and in the CVE records in December 2026. The notes say where the sources disagree.

The attacks are described to explain defenses. Tests that send malformed or disruptive frames belong on simulated radios or inside a shielded room, on equipment you own. In most countries, disturbing somebody else's network is a criminal offense.
:::

## Every boundary parses what the previous one forwards {.talk}

![D48. Trust boundaries and data flow, from the air to the management plane](../diagrams/D48-trust-boundaries.dot)

::: notes
Four boundaries, four different attackers:

1. *Air to firmware.* Everybody in range. The code is closed, written in C, and often runs without memory protection.
2. *Firmware to kernel.* A compromised or defective chip. Drivers used to trust their firmware. Lengths and indexes in events must be checked like any other external input.
3. *Kernel to daemon.* Management frames and information elements travel unchanged through `NL80211_CMD_FRAME` and scan results. The kernel does not clean them. The daemon parses the same bytes with another parser.
4. *Management plane to daemon.* Local processes, a web interface, a cloud agent. Here the attacker already has a foothold and looks for credentials or a better position.

The RADIUS server is an additional external input for an access point: its answers are parsed by hostapd.

Two properties make the picture worse on embedded products. The daemon usually runs as root, and the firmware has access to host memory through DMA when no IOMMU limits it. The rest of the module works on both.

Use this figure as a template for the threat model of a product. Replace each box with a component name and a version.
:::

## A scan is enough to reach three parsers {.talk}

| Frame received | Kernel | Daemon |
|---|---|---|
| Beacon, Probe Response | `cfg80211_inform_bss_frame_data()`, `ieee802_11_parse_elems_full()` | BSS table, `ieee802_11_parse_elems()` |
| Probe Request (AP) | forwarded | probe handling |
| Authentication (AP) | forwarded | SAE, PASN, FT |
| Association Request (AP) | forwarded | elements, multi-link |
| Public Action | partly | GAS, DPP, P2P, NAN |

::: notes
A client that is looking for a network parses the beacons of all networks around, including those of an attacker. The user does nothing. A device that scans in the background is exposed all day.

The formats explain the bugs. An information element is an identifier, a length of one byte, and data. That was simple in 1999. Since then came *extended identifiers*, *fragmentation* (elements larger than 255 bytes), *inheritance* (in a multiple-BSSID beacon, one frame describes several networks and each inherits elements from the first), and *nesting* (a multi-link element contains profiles, which contain elements, which may be fragmented). Each of these features has had memory bugs.

In the kernel, iterate with `for_each_element()` and its variants, which check the bounds. Never walk elements by hand. `struct ieee802_11_elems` contains pointers into the frame, or into a scratch buffer after defragmentation: their lifetime is a second trap, as the October 2022 case shows.

An access point exposes more than a client, since hostapd must answer strangers. Each optional protocol (GAS, DPP, WPS, P2P) adds a parser. What is not built cannot be attacked.
:::

## Protocol flaws: the standard itself allowed it

| Name | Year | Root cause | Main CVE |
|---|---|---|---|
| KRACK | 2017 | a key could be installed twice | CVE-2017-13077 to 13082, 13084, 13086 to 13088 |
| Dragonblood | 2019 | time and cache reveal the SAE password | CVE-2019-9494 |
| FragAttacks | 2021 | fragments and aggregates not bound to a key | CVE-2020-24586, 24587, 24588 |
| SSID Confusion | 2024 | network name not authenticated | CVE-2023-52424 |

::: notes
*KRACK.* Replaying message 3 made the client install the same key and reset its packet number. wpa_supplicant 2.4 and later was hit hardest: it had cleared the key from memory after the first installation and installed a key of zeros. Fixed by the patches of advisory 2017-1 and in release 2.7. CVE-2017-13084 (PeerKey) does not apply to hostap, according to its advisory.

*Dragonblood.* The conversion of a password into a curve point had a duration that depended on the password. Fixed in hostap 2.8, with more protection in 2.10; hash-to-element removes the cause. CVE-2019-9496, in the same release, is an implementation error: an unexpected confirm message terminated hostapd.

*FragAttacks.* Three design flaws: fragments kept in memory across connections, fragments encrypted with different keys joined, and the unauthenticated aggregation bit. Nine further CVEs concern implementations, for example accepting clear-text fragments.

*SSID Confusion.* The name is not always part of the key derivation. An attacker who relays frames can connect a client to another network for which it has the same credentials, while the user interface shows the expected name. This matters when a VPN switches itself off on "trusted" networks. Mitigations in 2.11: `ssid_protection=1`, disabled by default, and a check of the name when beacon protection is used.
:::

## The fixes are now a few lines you can point to

```c
/* net/mac80211/rx.c, ieee80211_rx_h_defragment(), Linux 7.3 */
/* Prevent mixed key and fragment cache attacks */
if (entry->key_color != rx->key->color)
	return RX_DROP_U_BAD_KEY_COLOR;
```

```c
/* net/wireless/util.c, ieee80211_amsdu_to_8023s(), Linux 7.3 */
/* mitigate A-MSDU aggregation injection attacks, to be
 * checked when processing first subframe (offset == 0).
 */
if (offset == 0 && is_amsdu_aggregation_attack(&hdr.eth, skb, iftype))
	goto purge;
```

::: older
FragAttacks fixes are in 5.10.42, 5.4.124, 5.12.9, and all later releases of these branches.
:::

::: notes
Each key receives a unique number when it is installed, its *color*. The first fragment records the color, and the following ones must have the same. This stops the mixed key attack, and also the cache attack, because a new connection has new keys. The packet numbers of the fragments must also be consecutive (`RX_DROP_U_NONSEQ_PN`).

The second excerpt is a heuristic. When an ordinary frame is presented as an aggregate, its LLC/SNAP header takes the place of the destination address of the first subframe. A frame whose first destination address looks like that header is dropped. The complete solution is SPP (Module 19), which needs both sides.

These lines protect frames processed by mac80211. With a full-MAC device, or when the hardware reassembles and splits aggregates, the same check must exist in the firmware or driver. Ask the vendor for a statement on each of the three identifiers, and test with the public FragAttacks tool on your own equipment.

The drop reasons can be observed with the `kfree_skb` tracepoint (Module 9). On a deployed product, a counter that increases there is a signal worth reporting.
:::

## Queued frames outlive the key that should protect them

- An AP stores frames for a sleeping client
- The attacker, using the victim's address, sets the **power-save bit**, then reconnects
- The key is replaced or removed, the queue is not
- Frames leave in clear text, or encrypted for the attacker: CVE-2022-47522

::: pitfall
PMF does not protect the power-save bit: it is in the header of every frame, in the clear.
:::

::: notes
"Framing Frames" (Schepers, Ranganathan, Vanhoef, USENIX Security 2023) describes two families. *MacStealer* is the test tool for the second.

*Leaking the queue.* The attacker puts the victim to sleep with a forged frame, makes the AP drop the pairwise key with an unprotected authentication or association frame, and wakes it up. According to the paper, Linux 5.5 sent the queue in clear text. Since 5.6, mac80211 drops data frames when the link should be encrypted and has no key. The authors also found races when encryption is done by the hardware.

*Overriding the security context.* This one needs valid credentials of the same network, but a different identity. The victim sends a request. The attacker disconnects it, connects with the victim's MAC address, and receives the answer, encrypted with the attacker's own key. Client isolation does not see anything abnormal, since the frame goes to the right address.

In Linux 7.3, destroying a station flushes its queues when hardware encryption is used, before the key disappears. The comment in `net/mac80211/sta_info.c` gives this reason. The code is absent from 6.1.196.

*Defense against the second family*: refuse the quick reuse of a MAC address by another identity, separate users by VLAN, and use end-to-end encryption.
:::

## Client isolation is not a security boundary

- "AirSnitch" (NDSS 2026): **every** tested router and network fell to at least one bypass
- Not standardized: each vendor isolates one layer, and forgets another

| Bypass | Idea | Counter |
|---|---|---|
| Abusing the GTK | send with the shared group key, directly to the victim | random group key per client |
| Gateway bouncing | go through the router at the IP layer | filter at layer 3 too |
| Port stealing | use the victim's MAC address on another BSSID | one VLAN or bridge per trust level |

::: notes
The paper (Zhou, Pu, Liu, Qian, Tan, Krishnamurthy, Vanhoef) studies the option called *AP isolation* or *client isolation*, `ap_isolate=1` in hostapd. The attacker is an insider: it needs a connection to the network, or to another network of the same equipment, for example the guest one. Combined, the techniques give a machine-in-the-middle position.

Three causes are given: shared group keys, isolation enforced at only one layer, and a weak link between the identity of a client in the authentication, in the switch, and in the router.

What to do with hostapd and Linux:

- `disable_dgaf=1` gives each station a random group key. In 2.12.2 this applies to the 4-way handshake, the group rekey, fast transition, and WNM sleep. The paper points out that the Passpoint standard forgets several of these paths. Broadcast traffic stops, so ARP and IPv6 discovery need a proxy.
- `per_sta_vif=1` creates one interface per station, with its own group key.
- `ap_isolate=1` stays useful as a first filter. Add bridge port isolation, and an `nftables` rule that refuses traffic from the interface to itself.
- Use a separate bridge for each network. OpenWrt 24.10 and DD-WRT resisted port stealing in the tests for this reason.

In the product documentation, describe isolation as a reduction of exposure, not as a guarantee.
:::

## October 2022: five kernel bugs in one beacon format {.talk}

| CVE | Bug | Since | Fixed in 5.10 / 5.4 |
|---|---|---|---|
| CVE-2022-41674 | `u8` overflow, heap overflow | 5.1 | .148 / .218 |
| CVE-2022-42719 | use after free, multi-BSSID parsing | 5.2 | .149 / .219 |
| CVE-2022-42720 | reference count errors | 5.1 | .148 / .218 |
| CVE-2022-42721 | list corruption, endless loop | 5.1 | .148 / .218 |
| CVE-2022-42722 | NULL dereference, P2P device | 5.8 | .148 / not affected |

All five: fixed in 6.0.2, 5.19.16, and 5.15.74

::: notes
Sönke Huster (TU Darmstadt) reported them. The triggers are beacon frames. A device that scans is reachable, without connection or user action. The first three may allow code execution in the kernel, according to the CVE records.

The common cause is the *multiple BSSID* element, support for which arrived in 5.1. One beacon announces several networks, and the kernel must build the element list of each of them. In CVE-2022-41674, a length computed from attacker data was stored in 8 bits, so the allocation was too small for the copy. The next one is a matter of lifetime: a parsed structure kept pointers to a temporary buffer that had been freed.

`cfg80211_copy_elem_with_frags()` in 7.3 shows the present style: every copy receives the remaining space and returns zero if the element does not fit.

Sources: CVE records, the oss-security messages of 13 October 2022, and the kernel.org ChangeLogs. The introduction versions are those of the researcher and of the records. One record says "before 5.19.16" for CVE-2022-41674, without a lower bound. A sixth patch, "ensure length byte is present before access", was published with them and has no CVE.

What it teaches: *a stable update is the only defense*. No configuration option removed this parser.
:::

## June 2026: link number 15 in an array of 15 {.talk}

```c
/* src/ap/ieee802_11_eht.c, hostapd_process_ml_assoc_req(),
 * hostapd 2.12.2, abridged */
control = WPA_GET_LE16(pos);
link_id = control & BASIC_MLE_STA_CTRL_LINK_ID_MASK;
if (link_id >= MAX_NUM_MLD_LINKS) {	/* the added check */
	wpa_printf(MSG_DEBUG,
		   "MLD: Invalid Link ID in Per-STA Profile subelement");
	goto out;
}
link_info = &info->links[link_id];
```

- CVE-2026-58374: a 4-bit field allows 0 to 15, the array has entries 0 to 14
- Association request, before the 4-way handshake, no credentials
- hostapd 2.11 and snapshots before 2.12, with `CONFIG_IEEE80211BE`

::: notes
The upstream advisory is hostap 2026-1, dated June 5, 2026. The CVE was assigned at the end of June, with a CVSS base score of 6.5. The confirmed effect is the termination of the process, thus a denial of service, and a small memory corruption that upstream considers unlikely to be exploitable.

The advisory is wider than the CVE. It lists eight commits, which also cover the length of the common information field and the scan results processed by **wpa_supplicant 2.11**. A client is therefore concerned too. The CVE text describes only the hostapd function.

*Versions.* The advisory gives 2.11 and later snapshots. The structured data of the CVE record marks every version below 2.12 as affected. Release 2.10 has no such code, and the Debian tracker states "vulnerable code not present". An automatic scanner based on the record alone reports a false positive there. Keep this example for the slide on vulnerability management.

*Fix*: 2.12, or the patches for 2.11 published with the advisory. Move directly to 2.12.2, since 2.12.1 corrects other memory errors in this family of code.

*Mitigation without an update*: build without `CONFIG_IEEE80211BE` if the product does not use Wi-Fi 7.

The lesson is ordinary: a mask is not a bounds check.
:::

## Two daemons accepted a success that nobody proved {.talk}

| | CVE-2023-52160 | CVE-2023-52161 |
|---|---|---|
| Daemon | wpa_supplicant up to 2.10 | iwd before 2.14, in AP mode |
| Error | PEAP: a success message accepted before phase 2 | message 4 accepted without message 2 |
| Result | client joins a fake enterprise network | attacker joins a protected network |
| Condition | server certificate **not** verified | iwd used as access point |

```c
/* src/eapol.c, eapol_handle_ptk_4_of_4(), iwd 3.12 */
/* Ensure we received Message 2 and thus have a PTK to verify MIC */
if (!sm->handshake->have_snonce)
	return;
```

::: notes
These two bugs contain no memory error. A fuzzer that looks for crashes does not see them, and a memory-safe language would not have prevented them. They are errors in state machines: a message was accepted in a state in which it had no meaning.

*wpa_supplicant.* In PEAP, phase 1 opens a TLS tunnel, phase 2 authenticates the user inside it. An attacker who plays the server could send an inner success message at once. If the client does not verify the certificate, it connects without having received any proof. Release 2.11 changed the default to `phase2_auth=1`, which demands the inner authentication, except when a session is resumed or a client certificate was used. `phase2_auth=2` demands it always. The real correction remains `ca_cert` and `domain_match`.

*iwd.* In AP mode, message 4 was processed without a prior message 2. The key was then still all zeros, so an attacker could compute a valid integrity code. The excerpt shows the check present in 3.12. The client mode is not concerned.

*For your tests*: write negative cases for each state machine. Send each message too early, twice, and never. The hostap project has hundreds of such tests on mac80211_hwsim (Module 24).
:::

## Firmware is a computer you cannot inspect

- A closed real-time system with its own parsers, reachable from the air
- **PCIe**: DMA into host memory, limited only by an IOMMU
- **SDIO, USB**: no direct DMA, but events parsed by the driver
- Signature checks, when present, are done by the chip, with the vendor's key

```sh
dmesg | grep -i -e firmware -e iommu      # version loaded, IOMMU state
ls /sys/class/net/wlan0/device/iommu_group/devices
```

::: embedded
On many SoCs the integrated radio shares memory with the main CPU. Ask the vendor what limits its access.
:::

::: notes
Kr00k (CVE-2019-15126) is the reference: Broadcom and Cypress chips sent buffered frames encrypted with a key of zeros after a disconnection. The host software was correct. Only a new firmware corrected it, and many products never received one.

Research has also shown complete paths, from a frame to code execution in a chip, then to the host. The second step is where the system designer can act:

- *IOMMU*: verify that it exists for this device, that it is enabled, and that the group contains only this device. The first `iommu.passthrough=0` boot sometimes reveals a driver bug: better now than after production. Strict mode (`iommu.strict=1`) closes the window of deferred invalidation, at a cost in throughput.
- *Driver validation*: treat lengths and indexes from firmware as hostile. Review the event handlers of an out-of-tree driver with this question.
- *Versions*: record the firmware version at boot and report it. `linux-firmware` is a package with its own security updates.
- *Integrity*: the kernel loads any file from `/lib/firmware`. If the chip does not verify a signature, protect the file with dm-verity or IMA.

A vendor blob that nobody can update is a known risk. Write it in the risk analysis, with the end date of the vendor support.
:::

## Availability cannot be guaranteed, only improved

| Attack | Partial defense |
|---|---|
| Forged deauthentication | PMF required |
| Forged channel switch | beacon protection |
| Authentication or SAE flood | anti-clogging token, `max_num_sta` |
| Association flood | SA Query protects existing sessions |
| Long reservations of the medium | detection only |
| Jamming | detection, wired or cellular fallback |

::: notes
Radio is a shared medium: a transmitter that ignores the rules stops everyone. Say it clearly to a customer. A safety function must never depend on Wi-Fi alone.

What can be improved is the *cost* of the attack, and the behavior of the product during and after it. PMF forces the attacker to be present and active during each connection attempt, in place of sending one frame per hour.

A flood of SAE commits aims at the CPU of the access point. `anti_clogging_threshold` limits it to senders that can receive an answer. Measure your board: how many commits per second can it process, and does routing continue in the meantime? If hostapd has no limit on CPU time (`CPUQuota=` in systemd), a flood also slows the other services.

Resilience is mostly good behavior: exponential back-off with a random part, storage of data during the interruption, a watchdog on *progress* rather than on *state*, and a report when the link returns. A fleet of a thousand devices that reconnects at the same second produces its own flood.

Beacon loss, reason codes, and `CTRL-EVENT-UNPROT-BEACON` allow you to distinguish an attack from a bad signal. Send them to the back end.
:::

## Detect rogue access points with what the radio already hears

- Reference list: network name, BSSID, channel, security suites
- Alerts: same name with **other suites**, unknown BSSID, sequence number jumps, rate of deauthentication frames
- Sensor: a second radio in monitor mode, or the scan results of the product itself

```sh
iw phy phy1 interface add mon0 type monitor flags none
tcpdump -i mon0 -w - 'type mgt subtype deauth or type mgt subtype beacon'
```

::: pitfall
A BSSID proves nothing: it is copied as easily as a name. The security suites are a better signal.
:::

::: notes
A wireless intrusion detection system (WIDS) compares what is transmitted with what should be. A script around `iw dev wlan0 scan` every five minutes finds the common cases: a forgotten access point, a copy of the network in WPA2 or open, a network of the same name with a different vendor.

Dedicated sensors see more, since they stay in monitor mode and can listen to one channel for a long time. Kismet is the usual open source tool. One radio hops over channels and misses short events.

Useful signals, in order of confidence:

1. your network name with a weaker or different suite
2. two transmitters with the same BSSID: inconsistent sequence numbers, timestamps, or signal levels
3. deauthentication frames without protection on a network that requires PMF: an attack, or a defective device
4. a client of your site associated with an unknown network

In the lab results of this repository, one burst produced 2725 deauthentication frames in 5 seconds, against a threshold of 10. Choose thresholds from measurements on your own site.

*Response*: do not attack back. Sending deauthentication frames to an unknown network is illegal in many places, and useless with PMF. Locate the source and disconnect the wired port.
:::

## The attack tree shows which branches to cut first {.talk}

![D49. Attack tree for a connected device, with one defense to cut each branch](../diagrams/D49-attack-tree.dot)

::: notes
Read it from left to right: each level is an alternative ("or"). The attacker needs one open path, the defender must cut all of them.

Use the tree in a review:

- *Cost*: a dictionary attack costs an afternoon and a graphics card. A firmware exploit costs months. Close the cheap branches first. Most products still have at least one open path under "obtain access" or "become the network".
- *Coverage*: a defense that cuts a complete subtree is worth more. A regular update channel cuts the three branches of "run code". Certificates cut both the dictionary and the fake access point.
- *Residual risk*: some branches cannot be cut, only made smaller. Firmware is the usual example. Write down who accepted the risk, and until when.

The tree stops at the Wi-Fi layer. After it come the services of the device: a perfect wireless configuration does not protect an open debug port. Assume that an attacker will be on the network one day, and use authenticated, encrypted application protocols.

For the short talk, end with this slide and one sentence: *update, authenticate the network, isolate by role*.
:::

## Kernel hardening starts with what you do not build

- Build only the driver, bus, and modes you use: no `CONFIG_MAC80211_MESH`, `CONFIG_CFG80211_WEXT`, `CONFIG_NL80211_TESTMODE`
- Keep `CONFIG_CFG80211_REQUIRE_SIGNED_REGDB`
- `CONFIG_FORTIFY_SOURCE`, `CONFIG_INIT_ON_ALLOC_DEFAULT_ON`, `CONFIG_SLAB_FREELIST_HARDENED`
- `CONFIG_MODULE_SIG_FORCE`, IOMMU on, no debugfs in production
- P2P device interfaces: not created if not used

::: notes
A general-purpose kernel contains drivers for hundreds of devices. On an embedded product you know the radio. A driver that is not present cannot be loaded by a USB key plugged into the product. For the USB case, also set `authorized_default=0` for external ports.

*Modes*: mesh, IBSS, P2P, and NAN bring code reachable by radio. Mesh is a compile option of mac80211. Others can only be avoided by not creating the interfaces. CVE-2022-42722 required a P2P device, which some network managers create by default.

*Memory protections*: `CONFIG_FORTIFY_SOURCE` detects a part of overflows in `memcpy()`, and the 802.11 structures have been annotated with `__counted_by` and `struct_group()` for it. Zeroing allocations limits leaks. In the test build only, add KASAN and lockdep.

*Debug interfaces*: debugfs of mac80211 contains the encryption keys (`keys/*/key`). In the lab the file is readable by root only, but it makes the theft easy after a compromise. Do not mount debugfs, or disable `CONFIG_MAC80211_DEBUGFS`.

*Monitor mode and injection* cannot be removed by an option. Restrict `CAP_NET_ADMIN` and `CAP_NET_RAW` to the daemon.

An option in a configuration file is an intention. Verify it on the target with `/proc/config.gz` or the build artifact in CI (Lab L19).
:::

## hostapd needs two capabilities, not root

```ini
[Service]
ExecStart=/usr/sbin/hostapd /etc/hostapd/hostapd.conf
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_RAW
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
RuntimeDirectory=hostapd
RuntimeDirectoryMode=0750
ProtectKernelModules=yes
RestrictNamespaces=yes
RestrictAddressFamilies=AF_NETLINK AF_PACKET AF_UNIX AF_INET AF_INET6
MemoryDenyWriteExecute=yes
SystemCallFilter=@system-service
SystemCallArchitectures=native
```

```text
CapBnd: 0000000000003000   NoNewPrivs: 1   wpa_state=COMPLETED
```

::: notes
The last line comes from the lab image. hostapd 2.12.2 was started with a bounding set of `CAP_NET_ADMIN` and `CAP_NET_RAW` (mask 0x3000) and without new privileges, and a client connected with SAE-EXT-KEY. The complete unit was checked for syntax with `systemd-analyze verify`, but the seccomp filter was **not** exercised here. Lab L19 measures the effect with `systemd-analyze security`, and your own features may need more: test a rekey, a channel change, DFS, and a restart.

iwd delivers a similar unit upstream (`src/iwd.service.in`), with `DevicePolicy=closed` and access to `/dev/rfkill` only. The upstream wpa_supplicant unit contains no protection at all: distributions, or you, must add it.

The bridge options of hostapd write in `/proc/sys/net`, so do not add `ProtectKernelTunables=yes` without a test.

A compromised daemon with `CAP_NET_ADMIN` still controls the network. The sandbox prevents persistence, access to other secrets, and loading modules. For a finer policy, use SELinux or AppArmor: which files, which sockets, which D-Bus names. wpa_supplicant can also separate privileged operations into another process, `wpa_priv` (`CONFIG_PRIVSEP`), an old option that is rarely tested today.

Add `LimitCORE=0`: a core file contains keys.
:::

## A hardened access point fits on one slide

```ini
wpa=2
wpa_key_mgmt=SAE SAE-EXT-KEY
rsn_pairwise=CCMP GCMP-256
ieee80211w=2
beacon_prot=1
sae_pwe=1
ssid_protection=1
transition_disable=0x01
ap_isolate=1
disable_dgaf=1
bridge=br-iot
ctrl_interface_group=0
```

- One name, one bridge, and one set of firewall rules per trust level
- Client side: `key_mgmt=SAE` or EAP-TLS with `domain_match`, and no stored open network

::: notes
Adapt it, line by line, with the reason in a comment. Several of these options exclude old clients, which is their purpose. Do this in a new network, move the clients, and remove the old one.

- `sae_pwe=1` refuses clients without hash-to-element. Use 2 if you do not control them.
- `transition_disable=0x01` tells clients to forget WPA2 for this network. It is hard to go back: a client that has received it refuses a WPA2 network of the same name.
- `ssid_protection=1` is new. Test it with your clients.
- `disable_dgaf=1` stops broadcast and multicast to the clients. mDNS discovery no longer works, and ARP needs a proxy (`proxy_arp`). For an IoT network that only talks to a gateway, that is a benefit.
- `ctrl_interface_group=0` restricts the control socket to root.

The network part has the same importance. An isolated bridge without a route to the internal network limits the effect of all the other failures, including the isolation bypasses of this module.

On the client, delete profiles that are no longer used. A stored open profile (`key_mgmt=NONE`) lets any transmitter with this name capture the device. Wi-Fi credentials used at provisioning must disappear afterward.
:::

## Store credentials so that a stolen device reveals one device

| Storage | Copy of the flash reveals | Suited to |
|---|---|---|
| Plain file, mode 0600 | everything | prototypes |
| Encrypted partition, key sealed in a TPM | nothing without the board | PSK, SAE |
| Private key in a TPM or secure element | nothing, key never leaves | EAP-TLS |
| OP-TEE with PKCS#11 | nothing without the board | EAP-TLS on Arm |

```ini
private_key="pkcs11:token=wifi;object=device"
```

::: notes
The question is not "is the secret encrypted?" but "what does an attacker obtain with a screwdriver and a flash reader?". With a passphrase shared by the whole site, one stolen device opens the network. With one credential per device, you revoke one.

A password must be given in clear to the daemon, since SAE and WPA2 compute with it. Encryption at rest protects a device that is switched off, provided that the key is bound to the hardware and to a verified boot. wpa_supplicant can fetch the password from an external source (`ext_password_backend`), and `mem_only_psk=1` prevents it from being written to the configuration file.

A private key is different: the operation can take place inside a token. PKCS#11 is the common interface for a TPM 2.0 (`tpm2-pkcs11`), a secure element, or OP-TEE, whose trusted application implements the same interface. The certificate is public and can stay in a file.

An option new in 2.12, `CONFIG_TLS_ENGINE_TRUSTED_PATH`, restricts the directories from which the PKCS#11 module is loaded. Since the module is a shared library executed in the daemon, its path must not be modifiable through D-Bus or a configuration file.

At factory reset, destroy the sealing key: it is faster and safer than erasing flash.
:::

## Three components, three update sources, one inventory

| Component | Follow | Typical delay |
|---|---|---|
| Kernel, mac80211, driver | linux-cve-announce, stable releases | days |
| hostapd, wpa_supplicant, iwd | w1.fi/security, oss-security, ChangeLogs | days to weeks |
| Firmware | vendor bulletins, linux-firmware | months, or never |

- The software bill of materials (SBOM) names **each** of them, with version and patches
- Record the build options: they decide if a CVE applies

::: notes
A Wi-Fi function is delivered by at least three suppliers. The SBOM often lists the first two and forgets the firmware, which has no package version. Include the file name, its hash, and the version it prints at boot. Yocto creates SPDX documents, and Buildroot has `make show-info` and `make pkg-stats`. Vendor drivers outside the kernel tree must be added by hand.

Matching by version number gives errors in both directions:

- *False positive*: a CVE of hostapd 2.11 reported on 2.10, or on a build without `CONFIG_IEEE80211BE`. Record the reason in a VEX statement ("vulnerable code not present").
- *False negative*: a vendor branch named "2.10" that contains multi-link code taken from a development version. Its number says nothing.
- *Backport*: a distribution corrects without changing the upstream version. Track commits, not numbers. For the kernel, the CVE announcements give the commit in each branch.

The releases of December 2026 are an exercise: 2.12.1 and 2.12.2 list many memory and logic corrections, and their ChangeLogs give no CVE number for them. A process that waits for a CVE number misses them. Follow the releases, and update by default.

Regulation now asks for this work. Module 23 covers the Cyber Resilience Act, its deadlines, and its reporting obligations.
:::

## Source walk: from a hostile beacon to the BSS table

| Step | Function | File |
|---|---|---|
| 1 | `ieee80211_scan_rx()` | `net/mac80211/scan.c` |
| 2 | `ieee80211_bss_info_update()` | `net/mac80211/scan.c` |
| 3 | `cfg80211_inform_bss_frame_data()` | `net/wireless/scan.c` |
| 4 | `cfg80211_gen_new_ie()` | `net/wireless/scan.c` |
| 5 | `ieee802_11_parse_elems_full()` | `net/mac80211/parse.c` |
| 6 | `wpa_bss_parse_basic_ml_element()` | wpa_supplicant `bss.c` |

::: notes
Follow one beacon and mark, in each function, where a length from the frame is used for the first time.

1. The entry point in softirq context. What is checked before the frame goes further? Is the interface scanning?
2. mac80211 gives the frame to cfg80211, then stores its own additions in the private part of the entry.
3. The common function for all drivers. One frame can create several BSS entries: multiple BSSID and multi-link.
4. The function at the center of the October 2022 bugs. Look at how inheritance is handled and how the size of the output is limited.
5. The element parser of mac80211. Find the allocation of the scratch buffer and where it is freed.
6. The daemon does the work again, with its own code. Find the comparison with `MAX_NUM_MLD_LINKS`, added by the 2026 fixes.

Unit tests exist for these parsers: `net/wireless/tests/scan.c`, `net/wireless/tests/fragmentation.c`, and `net/mac80211/tests/elems.c`. They run under KUnit without hardware. If you correct a parser in your tree, add a case there. Module 24 presents the fuzzers that produce such cases.
:::

## Common mistakes

- "Nobody connects to it, so nobody can attack it"
- Client isolation used as a security boundary
- A WPS or P2P parser in a product that never uses it
- Kernel updated, daemon and firmware forgotten
- Waiting for a CVE number before updating
- A sandbox never tested during a rekey or a channel change
- Fleet-wide passphrase in the image

::: notes
The first is the most expensive. The case studies of October 2022 and June 2026 needed no connection. A product that scans, or that announces an access point for its provisioning, is reachable by everyone in range.

Measure instead of asserting. For each measure, keep a proof: list of kernel options from the running target, output of `systemd-analyze security`, negotiated parameters from both ends, result of the negative tests.

**Lab L19: audit and harden an access point.** You receive a working but weak access point in the virtual machine. You write a first report, correct the configuration, place hostapd in a sandbox, and produce a second report. The check compares the two, and verifies that a client still connects. Keep the two reports: this format, before and after, is what a customer or an auditor expects.
:::

## Summary and review questions

- Firmware, kernel, and daemon parse frames from strangers
- Memory bugs, protocol flaws, and logic errors need different tests
- Isolation reduces exposure; VLANs and encryption separate
- Build less, sandbox, authenticate the network, update everything

1. Which code runs on a beacon from an unknown network?
2. Why could a fuzzer miss CVE-2023-52161?
3. Why does `ap_isolate=1` not stop an insider?
4. What does an IOMMU change after a firmware compromise?
5. Is hostapd 2.10 affected by CVE-2026-58374?
6. Which two capabilities does hostapd need?

::: notes
1. The firmware, the driver, `ieee80211_bss_info_update()` and `cfg80211_inform_bss_frame_data()` with the element parsers, then wpa_supplicant when it reads the scan results.
2. It is a logic error: a message was accepted in the wrong state. Nothing crashes and no memory is corrupted. A test of the expected state is needed.
3. The option blocks forwarding in the access point at layer 2. The insider knows the group key and can transmit directly to the victim, can pass through the gateway at layer 3, or can take over the victim's MAC address on another BSSID.
4. The chip reaches only the memory mapped for it, not the whole of RAM. The attacker must then find a second bug, in the driver.
5. No. The multi-link code appeared in 2.11, as the advisory says, although the version range of the CVE record suggests otherwise.
6. `CAP_NET_ADMIN` and `CAP_NET_RAW`, verified in the lab with a WPA3 connection. Other features may need more.
:::
