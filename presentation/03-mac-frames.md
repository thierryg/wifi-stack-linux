---
module: 3
title: The 802.11 MAC and its frames
part: I
minutes: 120
slides: 27
labs: L03
kernel: 7.3
---

## What happens on the air before the first IP packet?

After this module you can:

- name every field of an 802.11 header, and the kernel constant for it
- say which address is which, in all four cases
- follow an association frame by frame, and relate each frame to a kernel event
- explain contention, acknowledgment, and aggregation
- describe what roaming and address randomization change

::: notes
This is the reference module for the vocabulary of the standard. Later modules assume that participants can read a capture.

Keep a capture open next to the slides. The repository has two small ones made in the lab: `examples/capture/samples/lab-wifi.pcapng` (WPA2) and `examples/frames/samples/frames-sample.pcapng` (WPA3). They contain only synthetic addresses, so they can be shared.

The answer to the key question fits in one sentence, worth writing on the board now and completing during the module: discovery, authentication, association, key exchange, and only then an IP packet. In the lab trace used on a later slide, discovery takes 3.7 seconds, and all the rest takes less than 25 milliseconds.
:::

## A network is a set of cells with one name

| Term | Meaning |
|---|---|
| STA | station: any 802.11 device; an access point is one too |
| AP | station that gives access to the distribution system |
| BSS | basic service set: one cell, one AP and its stations |
| BSSID | 48-bit identifier of the BSS, usually a MAC address of the AP |
| SSID | network name, 0 to 32 *bytes*, not a string |
| ESS | extended service set: all BSSs that share an SSID and a network |
| DS | distribution system: what links the BSSs, usually Ethernet |

::: notes
The difference between SSID and BSSID explains many surprises. The user selects an SSID, and the device connects to a BSSID. One access point box often has six or more BSSIDs: one per band and per SSID. "The Wi-Fi changed" can mean another BSSID behind the same name.

The SSID is a byte array. It can contain a zero byte, a newline, or invalid UTF-8. Code that treats it as a C string truncates it at best. In a shell script or a web interface it is untrusted input, chosen by anyone within radio range.

An SSID is not an identity either. Anyone can advertise the same name. Only authentication proves that two BSSs belong to the same network, which is the subject of Module 19.

With Wi-Fi 7, one more level appears. An access point MLD (multi-link device) groups several BSSs, and has its own address, distinct from the BSSID of each link.
:::

## One header format serves every frame

![I05. Annotated 802.11 frame](../illustrations/I05-frame-format.svg)

::: notes
Start with the first two bytes. Frame control tells the receiver how to read the rest: the type, the direction, whether a fourth address is present, and whether the body is encrypted.

The header has a variable length. A data frame has 24 bytes, plus 6 for a fourth address, 2 for QoS control, and 4 for HT control when bit 15 is set. Always compute the length. The kernel uses `ieee80211_hdrlen()`, and code that assumes 24 bytes is a classic source of parsing bugs.

Only the body is protected. Addresses, sequence numbers, and sizes remain visible to anybody in range, on every network, including WPA3. An observer cannot read the content, but can see who talks, when, and how much.

The FCS (frame check sequence) is verified by the hardware. Damaged frames never reach the host, unless a monitor interface asks for them. When a capture shows no FCS, the driver removed it, and radiotap says so.
:::

## The kernel overlays structures on the frame

```c
/* include/linux/ieee80211.h, Linux 7.3 */
struct ieee80211_hdr {
	__le16 frame_control;
	__le16 duration_id;
	struct_group(addrs,
		u8 addr1[ETH_ALEN];
		u8 addr2[ETH_ALEN];
		u8 addr3[ETH_ALEN];
	);
	__le16 seq_ctrl;
	u8 addr4[ETH_ALEN];
} __packed __aligned(2);
```

- `__le16`: little-endian on the air; convert before arithmetic
- Test types with helpers: `ieee80211_is_beacon(fc)`, `ieee80211_is_data_qos(fc)`

::: pitfall
`sizeof(struct ieee80211_hdr)` is 30. Most frames have a 24-byte header.
:::

::: notes
The structure describes the largest common layout. Accessing `addr4` in a frame with three addresses reads the body instead. That is why the check of the length and of the frame control bits must come first.

`__packed` prevents padding, and `__aligned(2)` promises that the header starts on an even address, which lets the compiler use 16-bit accesses.

The helpers take the raw little-endian value and compare it with a constant that was swapped at compile time. They cost nothing. Run `sparse` on your code: it reports every place where `__le16` is used as a plain integer. On a little-endian machine these errors work by luck, and then fail on a big-endian router.

`struct ieee80211_mgmt`, in the same header, covers management frames. Its union gives a name to the fixed fields of each subtype, and a flexible `variable[]` array at the end marks where the elements start.
:::

## Three small fields drive most of the MAC

| Field | Content | Used for |
|---|---|---|
| Duration | microseconds still reserved | sets the NAV of listeners |
| Sequence number | 12 bits, modulo 4096 | duplicates, reordering |
| Fragment number | 4 bits | reassembly |
| TID | 4 bits in QoS control | access category, Block Ack session |
| A-MSDU present | 1 bit in QoS control | body holds several packets |
| Retry | 1 bit in frame control | this copy was sent before |
| PM | 1 bit in frame control | station announces that it sleeps |

::: notes
The sequence number belongs to a pair: one counter for each receiver and TID (traffic identifier) in QoS data. Twelve bits means that it wraps after 4096 frames: 41 ms at 100,000 frames per second. The kernel compares with `ieee80211_sn_less()`, which handles the wrap. Never compare with `<`.

The TID selects a priority from 0 to 7. It also identifies a Block Ack session, so each TID has its own window and its own reorder buffer at the receiver.

The PM bit is a one-bit protocol. When a station sends any frame with PM set, the access point starts to buffer its traffic. If the frame that clears the bit is lost, the access point keeps buffering, and the station sees a connection that is up and silent. Look for that bit when someone reports "Wi-Fi freezes, and a ping from the device wakes it".

::: security
The A-MSDU bit was not authenticated in the original design. One of the FragAttacks flaws uses it (Module 20).
:::
:::

## Addresses 1 and 2 name the radios, not the hosts

![I06. Address field usage in the four DS cases](../illustrations/I06-ds-addresses.svg)

::: notes
Ethernet needs two addresses, because the sender of the frame is its source. On Wi-Fi, an access point relays, so the radio that transmits is not always the host that wrote the packet.

Learn the invariant first: *address 1 receives, address 2 transmits*. The acknowledgment goes to address 2. Encryption keys belong to the pair of addresses 1 and 2. The ends of the path, DA and SA, take the other places.

The To DS and From DS bits select the layout. The comment in `ieee80211_data_to_8023_exthdr()` contains this same table, and the function that follows refuses a frame whose direction does not match the interface type. A station must not accept a frame with To DS set, and an access point must not accept one with From DS set. That check is a security measure as well as a sanity check.

Exercise: open the sample capture, filter on `wlan.fc.type == 2`, and name the four addresses for one uplink and one downlink frame.
:::

## Bridging a client needs four addresses

- A station with three addresses can send only as *itself*
- A bridge behind a station needs other source addresses
- Solution: 4-address mode, sometimes called WDS

```sh
iw dev wlan1 set 4addr on        # station side
# access point side, hostapd.conf:  wds_sta=1
```

The access point then creates one interface for this client: `wlan0.sta1`

::: notes
Uplink frames have three addresses: BSSID, SA, DA. SA is also the transmitter, so there is no place for the address of a machine behind the station. The usual symptom: someone bridges `wlan0` with `eth0` on a client device, and expects the machines behind `eth0` to reach the network.

The kernel refuses. cfg80211 marks a station interface with `IFF_DONT_BRIDGE` unless `use_4addr` is set, so the port cannot join a bridge at all.

With 4-address mode, transmitter and source are separate, and a bridge works. The access point must agree. hostapd with `wds_sta=1` creates an `AP_VLAN` interface for each such client, and the administrator adds it to the bridge. `results/modes-fouraddr.txt` shows it in the lab.

The mode is not negotiated by the standard, so interoperability between vendors is not guaranteed. Alternatives are routing, proxy ARP, or a mesh.

`NL80211_IFTYPE_WDS`, the old interface type, still exists in the enumeration, but mac80211 no longer supports it. Do not confuse the two.
:::

## Four frame types, four different owners

| Type | Examples | Built by |
|---|---|---|
| Management (0) | beacon, authentication, association, action | mac80211, daemon, or firmware |
| Control (1) | ACK, RTS, CTS, Block Ack, trigger | hardware, except BAR |
| Data (2) | QoS data, null data | mac80211 or firmware |
| Extension (3) | DMG beacon, S1G beacon | driver or mac80211 |

::: notes
Control frames have microsecond deadlines, so hardware creates them. You will not see your own ACKs on a monitor interface of the same device, and most devices do not report them. To see them, capture with a second radio. A BAR (Block Ack request) is the exception, because mac80211 can build one in software.

Data frames without data exist. A *null data* frame has no body, and carries only the PM bit or a request for an acknowledgment. mac80211 uses them to probe the access point and to change the power state. A trace of an idle station shows little else.

Action frames are the extension mechanism of the management plane. A category byte and an action byte follow the header: Block Ack setup (category 3), radio measurement (5), fast transition (6), wireless network management (10), and many more.

In a capture tool, type and subtype form one number. `wlan.fc.type_subtype == 8` is a beacon, and 0x28 is QoS data. The kernel constants keep the bits in place instead: `IEEE80211_STYPE_BEACON` is 0x0080.
:::

## Elements are type, length, value, up to 255 bytes

```c
/* include/linux/ieee80211.h, Linux 7.3 */
#define for_each_element(_elem, _data, _datalen)			\
	for (_elem = (const struct element *)(_data);			\
	     (const u8 *)(_data) + (_datalen) - (const u8 *)_elem >=	\
		(int)sizeof(*_elem) &&					\
	     (const u8 *)(_data) + (_datalen) - (const u8 *)_elem >=	\
		(int)sizeof(*_elem) + _elem->datalen;			\
	     _elem = (const struct element *)(_elem->data + _elem->datalen))
```

- Two checks before each step: header fits, then body fits
- Unknown elements are skipped, so old devices accept new frames

::: security
Beacons are parsed before any authentication. This loop handles data from any transmitter in range.
:::

::: notes
Beacons, probe responses, and association frames end with a list of elements (IEs, information elements, in older texts). Each has a one-byte ID, a one-byte length, and a body.

The macro is worth reading aloud. The first condition checks that two bytes remain, so that reading `datalen` is legal. The second checks that the announced body fits. Parsers written by hand often forget one of the two, and an attacker needs only a beacon to exploit it.

The macro stops silently on a truncated list. To know whether everything was consumed, call `for_each_element_completed()`. Strict parsing is a choice: rejecting a frame with trailing garbage can break interoperability with an existing access point.

Always use these helpers, `cfg80211_find_elem()`, and mac80211's own element parser. In 2022, several flaws in the parsing of multi-BSSID elements in `net/wireless/scan.c` were remotely reachable. Module 20 studies them.
:::

## One ID byte was not enough

| Element | ID | Content |
|---|---|---|
| SSID | 0 | network name |
| TIM | 5 | who has buffered traffic |
| RSN | 48 | ciphers, key management, PMF |
| Reduced neighbor report | 201 | other BSSs of the same device |
| Vendor specific | 221 | OUI, then private data; WMM uses it |
| Fragment | 242 | continuation of a long element |
| Extension | 255 | real ID in the next byte |

::: notes
Two limits of the format needed a patch in the standard.

*The number of IDs.* Element 255 says that the first byte of the body is an extended ID. HE capabilities are 255/35, EHT capabilities 255/108, and the multi-link element 255/107. The kernel names them `WLAN_EID_EXT_*`, and iterates over them with `for_each_element_extid()`.

*The size.* A body of exactly 255 bytes, followed by an element with ID 242, continues in that element. Reassembly is explicit: `cfg80211_defragment_element()` copies the parts into a buffer and stops at the first fragment shorter than 255 bytes.

A third rule applies to beacons that describe several BSSs. A profile inherits every element of the transmitted BSS, except those that it replaces, or that a *non-inheritance* element excludes. Saving air time in this way made the parser considerably more complex.

When Wireshark labels an element "unknown", look at the extended ID first. An older version of the tool may simply not know a Wi-Fi 7 or Wi-Fi 8 element.
:::

## The multi-link element describes one device, many links

```c
/* include/linux/ieee80211-eht.h, Linux 7.3 */
struct ieee80211_multi_link_elem {
	__le16 control;
	u8 variable[];
} __packed;
```

- `control`, bits 0-2: type (basic, probe request, reconfiguration, TDLS, priority access)
- `control`, bits 4-15: presence bitmap for the common part
- Then: common info with the MLD address, and one *per-STA profile* per link
- Long profiles are fragmented a second time, inside the element

::: notes
MLO (multi-link operation) is the subject of Module 12. Here, look only at what it does to the frame format.

In a beacon, the basic multi-link element says "this BSS is link 1 of the MLD with that address". In an association request, it contains a full profile for each additional link: the capabilities that the station would have sent if it had associated on that link. A single exchange on one link therefore sets up several.

The kernel validates it before any use. `ieee80211_mle_size_ok()` checks that every field announced in the presence bitmap fits into the element. Only then may the accessors be called, such as `ieee80211_mle_get_link_id()`.

The nested fragmentation is easy to miss. The outer element is fragmented with ID 242, and a per-STA profile inside it has its own fragment sub-element. In a hexadecimal dump, a missing byte in the middle of a profile is usually a fragment header.
:::

## Everybody waits, and the length of the wait is the priority

| Interval | 5 and 6 GHz | 2.4 GHz (short slot) | Used before |
|---|---|---|---|
| SIFS | 16 µs | 10 µs | ACK, CTS, next fragment |
| PIFS = SIFS + 1 slot | 25 µs | 19 µs | urgent AP actions |
| DIFS = SIFS + 2 slots | 34 µs | 28 µs | legacy data |
| AIFS = SIFS + AIFSN slots | 34 µs or more | 28 µs or more | QoS data |

- *CSMA/CA*: listen, wait, draw a random number, count down, transmit
- A radio cannot detect a collision while it transmits, so it must avoid it

::: notes
The medium is shared, without a coordinator. Each station senses it before transmitting: carrier sense multiple access with collision avoidance.

The interframe spaces create an order without any message. After a data frame, the receiver answers after a SIFS. Nobody else can start, because every other device waits longer. The exchange is protected by silence.

A slot is 9 µs. It is the time needed to detect a transmission and to change from receive to transmit. It assumes a propagation time of about a microsecond, so links of several kilometers need a larger value: `iw phy phy0 set distance` or `set coverage` changes it.

Two mechanisms detect activity. *Physical* sensing measures energy, and looks for a preamble. *Virtual* sensing uses the duration field of the frames that were heard. The channel is idle only if both agree.

This logic is in hardware. The host gives parameters, and receives a result: acknowledged or not.
:::

## Each access category runs its own countdown

![D06. EDCA channel access for one access category](../diagrams/D06-edca-access.dot)

::: notes
EDCA (enhanced distributed channel access) is the version of the algorithm that all current devices use. A device has four instances of this loop, one per access category, and they compete with each other as they do with other stations. If two of them reach zero together, the higher priority transmits, and the other behaves as after a collision.

Follow the freeze arrow. When the channel becomes busy, the counter stops. It resumes later from the same value. A station that has waited keeps its advantage, so nobody starves.

Follow the failure arrow. Without an acknowledgment, the contention window doubles. With a CWmin of 15, the sequence is 15, 31, 63, up to 1023. The sender cannot tell a collision from a weak signal, so it slows down in both cases.

The retry limit appears in `iw phy` as "Retry short limit". cfg80211 starts with a default of 7. Many devices with firmware rate control apply their own.

A group-addressed frame leaves this diagram after the transmission box: no acknowledgment, no retry.
:::

## EDCA parameters set priority in microseconds

| Category | Priority (UP) | AIFSN | CWmin / CWmax | TXOP limit | Mean wait, 5 GHz |
|---|---|---|---|---|---|
| `AC_VO` voice | 6, 7 | 2 | 3 / 7 | 1.504 ms | 47.5 µs |
| `AC_VI` video | 4, 5 | 2 | 7 / 15 | 3.008 ms | 65.5 µs |
| `AC_BE` best effort | 0, 3 | 3 | 15 / 1023 | 0 | 110.5 µs |
| `AC_BK` background | 1, 2 | 7 | 15 / 1023 | 0 | 146.5 µs |

Defaults of `ieee80211_set_wmm_default()`, replaced by what the AP advertises

::: notes
The mean wait is AIFS plus half of CWmin in slots. For voice: 16 + 2 x 9 + 1.5 x 9 = 47.5 µs. For best effort: 16 + 3 x 9 + 7.5 x 9 = 110.5 µs. Priority is statistical, not absolute, and a best effort frame sometimes wins.

A TXOP (transmit opportunity) is the right to hold the channel. With a limit of zero, the station sends one frame or one aggregate per contention. With a limit of 3 ms, it may send several, separated by a SIFS.

The values come from the access point, in the WMM parameter element. hostapd sets them with `wmm_ac_be_aifs` and similar keys, where the window is written as an exponent: `cwmin=4` means 15.

The mapping from user priority to category is the array `ieee802_1d_to_ac[]` in `net/mac80211/wme.c`. Note that priorities 1 and 2 are *below* 0. For IP packets, the priority comes from the DSCP field, through `cfg80211_classify8021d()`.

A small contention window for voice has a cost: with many voice stations, collisions rise quickly.
:::

## RTS/CTS protects against stations you cannot hear

- **Hidden node**: A and C both reach the AP, but not each other; their frames collide
- RTS (request to send) and CTS (clear to send) carry a duration
- Everyone who hears the CTS sets the *NAV* and stays silent
- Cost: about 90 µs per exchange, small in front of a long aggregate

```sh
iw phy phy0 set rts 500        # RTS before frames of 500 bytes or more
```

::: notes
The NAV (network allocation vector) is a countdown timer. A station that decodes a frame addressed to somebody else loads the duration field into it, and considers the medium busy until it expires. This is virtual carrier sensing.

The CTS solves the hidden node problem because it comes from the access point. C cannot hear A, but it hears the CTS, which contains the duration of the whole exchange.

Loss that rises with the *load*, at a good signal level, suggests hidden nodes or collisions. Loss that is constant at low load suggests a weak signal. A test with a low RTS threshold separates the two: if throughput improves, collisions were the cause.

In practice, firmware often adds RTS by itself, for wide channels and for long aggregates, whatever the threshold says.

::: security
The NAV works on trust. A device that announces long durations silences its neighbors. This is a denial of service that no encryption prevents. Detect it by looking for unusual duration values in a monitor capture.
:::
:::

## A scan is a tour of the channels

| | Passive | Active |
|---|---|---|
| Station does | listen for beacons | send probe requests, then listen |
| Dwell time in mac80211 | `HZ / 9`, about 111 ms | `HZ / 33` twice, about 60 ms |
| Mandatory on | `NO_IR` and radar channels | - |
| Reveals the station | no | yes |

Lab trace: 38 channels in 3.73 s, or 98 ms per channel

::: notes
The dwell times come from the constants at the top of `net/mac80211/scan.c`, used when the host does the scan. The comment in `ieee80211_scan_get_channel_time()` says that the time to change channel is not even counted. A device with `.hw_scan` leaves all of this to firmware.

A beacon interval is about 102.4 ms, so a passive visit of 111 ms catches one beacon of each access point, if it is not lost. That is why a single scan does not always list every network. cfg80211 keeps the results in a cache and drops those older than 30 seconds (`IEEE80211_SCAN_RESULT_EXPIRE`).

During a scan, a connected station leaves its channel. It announces that it sleeps, so that the access point buffers its frames, and it comes back regularly. Latency rises for the duration of the scan. Periodic latency peaks, every few minutes, are very often a background scan requested by a network manager.

To shorten a scan, limit it: `iw dev wlan1 scan freq 2412 2437 ssid lab`, or `scan_freq` in a `wpa_supplicant` network block.
:::

## At 6 GHz, stations are told where to look

- 59 channels of 20 MHz: a blind scan takes seconds, and probing is restricted
- *PSC* (preferred scanning channels): one in four, 15 in total
- *Reduced neighbor report*: a 2.4 or 5 GHz beacon announces the 6 GHz BSS
- Some APs also send frequent unsolicited probe responses or FILS discovery frames

```c
/* include/net/cfg80211.h, cfg80211_channel_is_psc(), Linux 7.3 */
	return ieee80211_frequency_to_channel(chan->center_freq) % 16 == 5;
```

::: notes
FILS stands for fast initial link setup. A FILS discovery frame is a very short announcement, sent more often than beacons.

`cfg80211_scan_6ghz()` implements the strategy in two steps. cfg80211 first scans the lower bands. Then it reads the reduced neighbor reports in the results, builds a list of 6 GHz access points, and scans only their channels, plus the PSCs. Each entry has a BSSID, a short SSID (a 32-bit hash of the name), and flags such as "sends unsolicited probe responses".

User space asks for this behavior with `NL80211_SCAN_FLAG_COLOCATED_6GHZ`. Without the flag, every requested 6 GHz channel is visited.

Consequences in the field:

- A 6 GHz-only access point, on a channel that is not a PSC, is hard to discover. Choose a PSC as the primary channel.
- If the 2.4 and 5 GHz radios are off, their neighbor reports disappear as well.
- When a 6 GHz network is not visible, check the regulatory domain first, then the neighbor report in the 5 GHz beacon.
:::

## A station climbs four states, one exchange at a time

![D04. Station states: names of the standard and of mac80211](../diagrams/D04-station-states.dot)

::: notes
The standard gives each pair of stations a state, and each state permits some classes of frames. A frame of a class that the state does not permit leads to a deauthentication, with reason 6 or 7. Those reason codes mean "you are not where you believe you are", typically after an access point restarted.

mac80211 has the same four steps in `enum ieee80211_sta_state`, plus `IEEE80211_STA_NOTEXIST` for creation and removal. The function `sta_info_move_state()` moves one step at a time, and calls the driver's `.sta_state` at each step. The comment in the enumeration insists on the order.

The word *authentication* is a trap. The step from state 1 to state 2 proves nothing on an open or WPA2 network. It is a leftover from 1997. Real authentication is in the SAE exchange, which uses these frames, or in the EAP exchange and the 4-way handshake, which happen in state 3.

State 3 is where a station with a wrong WPA2 password stays. It is associated, it appears in the station list, and it cannot send data. Look at the `authorized` flag in `iw station dump`.
:::

## Ten frames lie between a scan and the first packet

![D05. Scan to first data frame, WPA2-Personal on a SoftMAC device](../diagrams/D05-scan-to-data.mmd)

::: notes
This diagram is the backbone of the course. Modules 6, 7, 18, and 19 each enlarge a part of it.

The timing below is from `results/stack-assoc.txt` (Linux 7.3.8, simulated radio):

- scan started: 0 ms
- scan finished: 3728 ms, over 38 channels
- station entry created: 3734 ms
- authentication accepted: 3735 ms
- association accepted, "connected": 3740 ms
- last message of the 4-way handshake acknowledged: 3752 ms

So discovery is more than 99% of the time. A product that must connect quickly should remember the last channel and scan it first. On real hardware the exchanges take longer than here, especially with SAE or a remote RADIUS server, but the ratio often remains.

Each failure has a place in the diagram. No answer to the authentication frame: signal, or MAC filter. A status code in the response: AP policy. Handshake that stops after message 2: wrong password. Handshake complete and no DHCP answer: VLAN or DHCP, not Wi-Fi.
:::

## Every unicast frame is acknowledged, or sent again

- The receiver sends an ACK one SIFS after a correct FCS
- No ACK: the sender retries, with the *Retry* bit set
- A lost ACK creates a duplicate; the receiver must drop it

```c
/* net/mac80211/rx.c, ieee80211_rx_h_check_dup(), Linux 7.3, abridged */
	if (unlikely(ieee80211_has_retry(hdr->frame_control) &&
		     rx->sta->last_seq_ctrl[rx->seqno_idx] == hdr->seq_ctrl)) {
		I802_DEBUG_INC(rx->local->dot11FrameDuplicateCount);
		rx->link_sta->rx_stats.num_duplicates++;
		return RX_DROP_U_DUP;
	}
```

::: notes
The acknowledgment is generated by hardware before the host sees the frame. It means "the FCS was correct". It does not mean that the frame was decrypted, accepted, or delivered. A frame may be acknowledged and then dropped by mac80211, and the sender will never know. Module 9 lists the reasons.

The duplicate test needs both conditions: the Retry bit and the same sequence control value. The code keeps one last value for each TID, in `seqno_idx`.

Retries hide problems. A link with 30% loss on the air may show no loss at the IP layer, only a lower rate and more delay. Read `tx retries` and `tx failed` in the station statistics, and compute the ratio with `tx packets`.

Frames to a group address have none of this. They are sent once, without acknowledgment, at a basic rate.

`RX_DROP_U_DUP` is also a drop reason visible to tracing tools: *debug only*, but very useful.
:::

## Splitting for bad channels, grouping for good ones

| | Fragmentation | A-MSDU | A-MPDU |
|---|---|---|---|
| Idea | one packet, several frames | several packets, one frame | several frames, one transmission |
| Headers | one per fragment | one for all | one per frame |
| Encryption | per fragment | once | per frame |
| If one bit is lost | resend a fragment | resend everything | resend one frame |
| Limit | 16 fragments | MPDU of 11,454 bytes (VHT and later) | 64, 256, or 1024 frames |
| Use today | almost none | small packets | always |

::: notes
MSDU is a packet as the upper layer sees it, and MPDU is a frame with its MAC header. The two names then explain themselves: an A-MSDU aggregates packets, and an A-MPDU aggregates frames.

Fragmentation was designed for noisy channels at 2 Mb/s. It is obsolete, disables the fast path in mac80211 (Module 8), and its reassembly rules contained design flaws that were published as FragAttacks in 2021. Leave the threshold off.

A-MPDU is what makes Wi-Fi fast, as the airtime table in Module 2 shows. Each frame inside it has its own FCS, so a partial loss costs only the damaged frames.

A-MSDU removes more overhead, at a higher risk. One lost bit loses the whole group. Devices combine both: A-MSDUs of two to four packets inside an A-MPDU.

The limits of 64, 256, and 1024 frames are the Block Ack window for HT/VHT, HE, and EHT: `IEEE80211_MAX_AMPDU_BUF_HT`, `_HE`, and `_EHT`.
:::

## Block Ack trades many ACKs for one bitmap

1. **ADDBA request**: "TID 0, starting at 100, buffer of 64"
2. **ADDBA response**: accepted, possibly with a smaller buffer
3. Data in A-MPDUs; each is answered by one Block Ack with a bitmap
4. The sender resends the holes; the receiver *reorders*
5. **DELBA**, or a timeout, ends the session

One session per station, per TID, and per direction

::: notes
The receiver must deliver packets in order. When frame 105 is missing, frames 106 to 140 wait in a reorder buffer until 105 arrives, or until a timer releases them. This delay is invisible in counters and very visible in latency graphs: a peak of tens of milliseconds after a loss.

In mac80211, `agg-tx.c` and `agg-rx.c` hold the two sides. The driver takes part through `.ampdu_action`. The reorder buffer is in `rx.c`, unless the device reorders by itself and declares it.

A window that is out of step causes a stall. If the sender gives up on frame 105, it must tell the receiver to move on, by sending a BAR (Block Ack request). If the BAR is lost, the receiver keeps waiting.

ADDBA frames are action frames, so a monitor capture shows them. If a link is limited to a few tens of Mb/s with a good MCS, check that a session exists: `iw event`, the capture, or the `agg_status` file of the station in debugfs (*debug only*).
:::

## Roaming is a client decision, helped by three amendments

| Amendment | Gives | Mechanism |
|---|---|---|
| 802.11k | which APs are nearby | neighbor report, action category 5 |
| 802.11v | a suggestion to move | BSS transition management, category 10 |
| 802.11r | fast key setup | FT authentication, no full EAP and no 4-way handshake |

- The *station* chooses; an AP can only suggest or disconnect
- The decision runs in `wpa_supplicant`, `iwd`, or a FullMAC firmware

::: notes
Without help, a station that leaves a cell scans every channel, authenticates, associates, and repeats the 4-way handshake, or a full EAP exchange with a remote server. With 802.1X this can exceed one second, and a voice call breaks.

802.11k removes the blind scan. 802.11v lets the network balance the load, but the station may refuse. 802.11r derives keys for the target access point in advance. Its key hierarchy lets the four frames of authentication and reassociation replace the handshake.

Thresholds differ by program. iwd starts to look for a better access point at -70 dBm on 2.4 GHz and -76 dBm on 5 GHz (`RoamThreshold`, `RoamThreshold5G`). wpa_supplicant scans while connected only if `bgscan` is configured, or if a network manager asks for it. This difference explains many reports of "sticky clients".

::: security
802.11r changes key handling, and had its own flaw in the KRACK family. Enable it only between access points that share a protected channel for keys, and keep both sides up to date.
:::
:::

## MAC randomization hides an address, not a device

- **While scanning**: `NL80211_SCAN_FLAG_RANDOM_ADDR`; random address for each scan
- **While connected**: a stable random address per network, or a new one each time
- `wpa_supplicant`: `preassoc_mac_addr=1`, `mac_addr=1`
- `iwd`: `AddressRandomization=network`

What still identifies a device:

- sequence numbers, and the content of probe requests
- SSIDs of hidden networks that it asks for
- its login, once it is connected

::: notes
A fixed address in probe requests let shops and cities track phones. Random addresses solve that part. The locally administered bit, 0x02 in the first byte, marks them, so the second hexadecimal digit is 2, 6, A, or E.

The set of elements in a probe request is almost a fingerprint of the chipset and its software. The kernel offers `NL80211_SCAN_FLAG_RANDOM_SN` and `NL80211_SCAN_FLAG_MIN_PREQ_CONTENT` to reduce it. Drivers announce support, and mac80211 does so for sequence numbers when it scans in software.

Hidden SSIDs make things worse. A client must ask for them by name, everywhere it goes.

The other side of the subject is operational. Access control lists, DHCP reservations, licenses, and captive portals that use the MAC address stop working. Identify devices with a certificate (802.1X), not with an address that anyone can choose. For an embedded product, decide explicitly, document the default, and make it configurable: a customer may depend on a fixed address, and a privacy review may forbid it.
:::

## Source walk: read a frame as the kernel does

| Read | Question to answer |
|---|---|
| `ieee80211_hdrlen()` in `net/wireless/util.c` | How many header lengths are possible? |
| `ieee80211_data_to_8023_exthdr()` | Which frames does each interface type refuse? |
| `cfg80211_defragment_element()` in `scan.c` | What ends the reassembly? |
| `ieee80211_set_wmm_default()` | Where does 802.11b differ? |
| `cfg80211_scan_6ghz()` | When is a PSC skipped? |
| `sta_info_move_state()` in `sta_info.c` | What happens on an illegal transition? |

::: notes
Allow twenty minutes, in pairs, with two functions per pair.

`Documentation/networking/mac80211-auth-assoc-deauth.txt` is a good companion. It is a text description of the whole sequence between user space, mac80211, and the driver, maintained by the authors of the code. Compare it with diagram D05.

A hint for the fourth question: with 802.11b, the initial contention window is 31 instead of 15, and the TXOP limits for voice and video are longer, because the slow rates need more time to send the same frame.

For the last one, the function returns `-EINVAL` for a jump that skips a state. The state then stays as it was. When a step goes up, the driver is told first and may refuse. When it goes down, the driver must not fail.
:::

## Common mistakes

- Treating the SSID as a printable C string
- Assuming a 24-byte header
- Calling the first exchange "authentication" in a security analysis
- Believing that an ACK proves delivery to the application
- Bridging a client interface without 4-address mode
- Allowing or denying access by MAC address
- Looking for ACK frames in a capture made by the sender

::: notes
Ask participants which ones they have seen in production code. The first two are vulnerabilities as much as bugs.

Lab L03 follows this slide (30 minutes). Each participant receives a capture of a complete association, and labels every frame with its role and its sender. The exercise uses no key: everything that must be identified is visible in clear text. That is itself a lesson about what encryption does not hide.

If time is short, limit the lab to the frames between the first probe request and the first encrypted data frame. In the WPA2 sample capture they are fewer than 15 frames, among 66 beacons.
:::

## Summary and review questions

Management frames build the link, contention and acknowledgment carry the data, and elements extend everything.

1. Which address does the ACK go to?
2. Why can a client not be bridged with three addresses?
3. How does an element carry more than 255 bytes?
4. Compute the AIFS of `AC_BK` at 5 GHz.
5. A station is associated but cannot send data. Which state is it in?
6. Name two ways to find a 6 GHz AP without scanning 59 channels.
7. Which frame of an aggregate is resent after a loss?

::: notes
**Answers**

1. The transmitter address, address 2 of the frame that is acknowledged.
2. Its uplink frames have no field for a source other than the transmitter.
3. The body of 255 bytes is followed by one or more elements with ID 242, which continue it.
4. 16 + 7 x 9 = 79 µs.
5. State 3, `IEEE80211_STA_ASSOC`. The 4-way handshake did not complete, so the port is not authorized.
6. The reduced neighbor report in a 2.4 or 5 GHz beacon, and a scan limited to the preferred scanning channels.
7. Only the missing ones, as shown by the Block Ack bitmap. In an A-MSDU, the whole frame.
:::
