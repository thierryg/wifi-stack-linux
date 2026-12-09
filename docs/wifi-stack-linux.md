---
title: "Wi-Fi and IEEE 802.11 on GNU/Linux"
subtitle: "A technical reference: radio and PHY, the 802.11 MAC, frame formats, security from WEP to WPA3, the Linux cfg80211/mac80211/nl80211 stack and drivers, wpa_supplicant/iwd/hostapd, tools, monitor mode and injection, attacks and intrusion detection, and programming in C, C++23, Rust, Go, Node.js and Python 3"
author: "Thierry GAYET"
date: "December 2026 edition (Linux 7.3, wireless-next, wpa_supplicant 2.11, iwd 3.x, hostapd 2.11)"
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
| wpa_supplicant / hostapd | 2.11 | WPA3/SAE, OWE, 802.11ax/be support |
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

# 6. Topologies

![Figure 6.1: infrastructure BSS/ESS, ad-hoc IBSS, mesh and Wi-Fi Direct](diagrams/ch06-topologies.svg)

| Mode | What it is | Linux `iw` type |
|---|---|---|
| **Infrastructure BSS** | stations associate to an access point; the common case | `managed` (station), `AP` (hostapd) |
| **ESS** | several APs sharing one SSID and a distribution system; roaming between them | — |
| **IBSS (ad-hoc)** | stations talk peer-to-peer with no AP | `ibss` |
| **Mesh (802.11s)** | self-forming multi-hop network with peer links and HWMP routing | `mesh` |
| **Wi-Fi Direct (P2P)** | devices negotiate a group owner (a soft AP); used by Miracast, printing | `P2P-client`/`P2P-GO` |
| **TDLS** | two associated stations set up a direct link that bypasses the AP | tunneled |
| **Monitor** | capture every frame on a channel; no association (Chapter 17) | `monitor` |

A single Linux radio advertises which of these **interface modes** and
**combinations** it supports (`iw list` → "valid interface combinations"), e.g.
"1 managed + 1 AP" to run a client and a soft-AP at once. This matters for
hostapd, Wi-Fi Direct and monitor-while-connected.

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

# 8. Management Frames and Information Elements

Beacons, probe responses and association frames carry a list of
**information elements** (IEs): tag–length–value fields that advertise
everything about a network. Reading them is how `iw scan` tells you a network's
name, security and capabilities, and how an attacker fingerprints — or an evil
twin clones — an AP.

| Element | Carries |
|---|---|
| SSID | the network name (empty = hidden) |
| Supported Rates / Extended Rates | legacy data rates |
| DS Parameter Set | the channel number |
| Country (802.11d) | regulatory domain and per-channel power |
| TIM | buffered-traffic map for power-save stations (beacon only) |
| **RSN** | WPA2/WPA3: pairwise/group ciphers, AKM (PSK, SAE, 802.1X, OWE), PMF capability/requirement |
| HT/VHT/HE/EHT Capabilities & Operation | 802.11n/ac/ax/be parameters (width, MCS, streams) |
| RM Enabled Capabilities (802.11k) | radio-measurement support |
| Mobility Domain (802.11r), BSS Transition (802.11v) | roaming |
| Vendor Specific | WPS, WMM/WME, and vendor data (OUI-tagged) |

A full decode of a captured beacon with Wireshark (`wlan_mgt.tag`) or `tshark`
shows all of these; §18 uses the RSN element to tell WPA2 from WPA3 and to spot
a downgrade.

# 9. Security: WEP to WPA3

![Figure 9.1: the WPA2 and WPA3 key hierarchy and the 4-way handshake](diagrams/ch09-security.svg)

## 9.1 The generations at a glance

| Scheme | Year | Auth | Cipher | Status |
|---|---|---|---|---|
| **WEP** | 1997 | Open/Shared, static key | RC4 | **broken** (recoverable in minutes); never use |
| **WPA / TKIP** | 2003 | PSK or 802.1X | RC4 + TKIP MIC | deprecated; interim fix for WEP |
| **WPA2 / CCMP** | 2004 | PSK or 802.1X | **AES-CCMP** | still widespread; KRACK-patched |
| **WPA3 / SAE** | 2018 | **SAE** (PSK) or 802.1X | AES-CCMP / **GCMP-256** | current; dictionary- and KRACK-resistant |
| **OWE** | 2018 | none (opportunistic) | CCMP | "enhanced open": encryption without a password |

## 9.2 Personal vs Enterprise

- **Personal (PSK/SAE).** A pre-shared passphrase becomes the **PMK**. Simple;
  everyone shares the secret.
- **Enterprise (802.1X/EAP).** Each user authenticates to a **RADIUS** server
  through an **EAP** method; the PMK is derived per-session. The AP is the
  *authenticator*, the station the *supplicant* (hence `wpa_supplicant`), the
  RADIUS server the *authentication server*.

Common EAP methods: **EAP-TLS** (mutual certificates, strongest),
**PEAP-MSCHAPv2** and **EAP-TTLS** (server cert + inner password),
**EAP-PWD**, **EAP-SIM/AKA** (carrier). `wpa_supplicant` configures these per
network block.

![Figure 9.2: 802.1X/EAP enterprise authentication through a RADIUS server](diagrams/seq-eap.svg)

## 9.3 WEP, and why it died

WEP uses RC4 with a 24-bit IV concatenated to a static key. The IV is too short
and repeats; the RC4 key schedule leaks key bytes (the FMS and later attacks),
so capturing enough frames — or injecting to force traffic — recovers the key in
minutes. It is a historical artifact; a network offering only WEP should be
treated as open.

## 9.4 WPA2: RSN and CCMP

802.11i defined the **Robust Security Network**. The passphrase (or EAP session)
yields the **Pairwise Master Key (PMK)**; the 4-way handshake derives a fresh
**Pairwise Transient Key (PTK)** per association, and a **Group Temporal Key
(GTK)** protects broadcast/multicast. Data is encrypted and authenticated with
**AES-CCMP**.

## 9.5 The 4-way handshake

![Figure 9.3: the WPA2/WPA3 4-way handshake deriving the PTK](diagrams/seq-4way.svg)

```text
Authenticator (AP)                         Supplicant (STA)
  both already hold the PMK (from PSK/SAE or 802.1X)
  1. EAPOL-Key (ANonce) ------------------->
                          <---------------- 2. EAPOL-Key (SNonce, MIC)
       STA now has ANonce+SNonce+MACs -> derives PTK
  3. EAPOL-Key (install PTK, GTK, MIC) ---->
                          <---------------- 4. EAPOL-Key (ACK, MIC)
       both install the PTK; data flows encrypted
```

The handshake proves both sides know the PMK **without sending it**, and binds
fresh nonces so each session's keys differ. Capturing messages 1–2 (or the
**PMKID** in message 1) is enough to mount an *offline* dictionary attack on a
weak PSK — the basis of the attacks in §18.

## 9.6 WPA3 and PMF

WPA3 fixes WPA2's two structural weaknesses:

- **SAE (Simultaneous Authentication of Equals, "Dragonfly").** Replaces the PSK
  step with a password-authenticated key exchange, so a captured handshake can
  **no longer** be dictionary-attacked offline, and gives forward secrecy. SAE
  runs in the Authentication frames before association.
- **PMF (802.11w, Protected Management Frames).** Authenticates and encrypts
  management frames — crucially **Deauthentication and Disassociation** — so the
  classic deauth attack (§18.1) stops working. PMF is *required* in WPA3 and in
  6 GHz, *optional* in WPA2.

**Transition modes.** "WPA2/WPA3 mixed" and "OWE transition" keep old clients
working but reopen the downgrade door; a WPA3-only, PMF-required network is the
hardened target (§18, §12).

## 9.7 WPS: convenient and dangerous

**Wi-Fi Protected Setup** lets a user join with an 8-digit PIN or a push button.
The PIN design leaks (it is checked in two halves, and the last digit is a
checksum), so an online brute force needs only ~11,000 attempts — the Reaver/
Pixie-Dust attack. **Disable WPS** on any network you control.

# 10. The Linux Wireless Stack

![Figure 10.1: the Linux Wi-Fi stack from applications to the radio](diagrams/ch10-linux-stack.svg)

## 10.1 The layers

| Layer | What it is |
|---|---|
| **Applications** | NetworkManager, systemd-networkd, your own tools |
| **Supplicant / AP daemon** | `wpa_supplicant` or `iwd` (station); `hostapd` (AP) — do auth, 4-way handshake, roaming |
| **nl80211 (netlink)** | the kernel⇄user-space API: commands (scan, connect, set key) and events (scan done, connected, deauth) |
| **cfg80211** | the kernel's configuration and regulatory core; the single API all drivers register with |
| **mac80211** | the soft-MAC layer: management, aggregation, rate control, crypto offload glue — used by SoftMAC drivers |
| **Driver** | SoftMAC (ath9k, iwlwifi, mt76…) on top of mac80211, or FullMAC (brcmfmac, mwifiex…) directly on cfg80211 |
| **Firmware** | loaded into the chip at probe (`/lib/firmware`) |

## 10.2 SoftMAC vs FullMAC

- **SoftMAC** — the host (mac80211) runs the 802.11 MAC: builds management
  frames, runs rate control and aggregation, hands PPDUs to the driver. Most
  Atheros, Intel, MediaTek and Realtek PCIe cards. More visibility and control;
  monitor mode and injection work well.
- **FullMAC** — the chip firmware runs the MAC; the driver (on cfg80211
  directly, not mac80211) just exchanges high-level commands. Most Broadcom
  (brcmfmac), Marvell (mwifiex) and many SDIO/embedded chips. Lower host load;
  monitor mode and injection are often limited or absent.

## 10.3 nl80211 and the old ioctl API

`nl80211` over **generic netlink** is the modern API; the tool `iw` is its
reference front end. The 1990s **Wireless Extensions (WEXT)** ioctl API — and the
`iwconfig`/`iwlist`/`iwspy` tools — are deprecated: they cannot express WPA,
HT/VHT/HE, mesh or regulatory details. Use `iw`, `nl80211` and the C examples in
Chapter 21; treat `iwconfig` output as legacy.

![Figure 10.2: an nl80211 scan request and the resulting events over netlink](diagrams/ch10-nl80211.svg)

## 10.4 Firmware

Nearly every Wi-Fi chip needs firmware loaded at probe via `request_firmware()`
from `/lib/firmware` (package `linux-firmware`):

| Vendor | Driver(s) | Firmware path |
|---|---|---|
| Intel | `iwlwifi` | `iwlwifi-*.ucode`, `.pnvm` (Wi-Fi 6E/7 platform NVM) |
| Qualcomm/Atheros | `ath10k`, `ath11k`, `ath12k` | `ath1*k/**/firmware-*.bin`, board files |
| MediaTek | `mt76*` | `mediatek/mt7*` |
| Realtek | `rtw88`, `rtw89` | `rtw88/`, `rtw89/` |
| Broadcom | `brcmfmac` | `brcm/brcmfmac*.bin` + per-board `.txt`/NVRAM |
| Marvell/NXP | `mwifiex` | `mrvl/` |

Firmware is a trust anchor and a frequent source of bugs and fixes — keep
`linux-firmware` current (§12).

# 11. Drivers in Depth

All in-tree drivers live under `drivers/net/wireless/<vendor>/`. The key
families:

| Driver | Chips | Type | Notes |
|---|---|---|---|
| `ath9k` | Atheros 802.11n PCIe/USB | SoftMAC | the reference open driver; excellent monitor/injection |
| `ath10k` | QCA 802.11ac | SoftMAC (firmware-heavy) | PCIe/SDIO/USB front-ends |
| `ath11k` / `ath12k` | QCA Wi-Fi 6 / 6E-7 | SoftMAC | newer, 6 GHz |
| `iwlwifi` | Intel (AX200/210, BE200) | SoftMAC | ubiquitous in laptops; `.pnvm` for 6 GHz/7 |
| `mt76` (mt7921, mt7996…) | MediaTek Wi-Fi 5/6/7 | SoftMAC | strong monitor/injection; popular for APs |
| `rtw88` / `rtw89` | Realtek Wi-Fi 5 / 6 | SoftMAC | widely embedded |
| `rtl8xxxu` | older Realtek USB | SoftMAC | — |
| `brcmfmac` | Broadcom (Raspberry Pi, many laptops/SDIO) | **FullMAC** | limited monitor/injection |
| `mwifiex` | Marvell SDIO/PCIe/USB | **FullMAC** | — |
| `wilc1000`, `wfx`, `mwifiex` | embedded/IoT | mixed | |
| `mac80211_hwsim` | **virtual** radios | SoftMAC | test the whole stack with no hardware (§20, §22) |

Inspect what is bound and what it supports:

```sh
lspci -k | grep -A3 -i network          # or: lsusb; readlink /sys/class/net/wlan0/device/driver
iw list                                 # bands, channels, interface modes, HT/VHT/HE/EHT capabilities
iw phy phy0 info | grep -A20 'Supported interface modes'
ethtool -i wlan0                        # driver and firmware version
```

# 12. Driver and Stack Hardening

The wireless stack has a large attack surface (it parses hostile frames from the
air) and powerful capabilities (monitor, injection, soft-AP). Harden it in order
of impact.

**Remove what is unused.** On a wired-only host, blacklist the driver and the
`cfg80211`/`mac80211` core so hostile-frame parsers never load:

```sh
# /etc/modprobe.d/wifi-off.conf
install iwlwifi  /bin/false
install mac80211 /bin/false
install cfg80211 /bin/false
blacklist iwlwifi
```

Or soft-disable at runtime: `rfkill block wifi`, and `nmcli radio wifi off`.

**Randomize MAC addresses** to resist cross-network tracking (the probe-request
and association address). NetworkManager: `wifi.scan-rand-mac-address=yes` and
`wifi.cloned-mac-address=random` (or `stable`); iwd:
`[General] AddressRandomization=network`; wpa_supplicant:
`mac_addr=1`, `preassoc_mac_addr=1`.

**Require modern security on anything you run.** For a client, prefer WPA3 and
set `pmf=2` (required) where supported; for an AP (hostapd), see §12-AP below.

**Set the correct regulatory domain** (`iw reg set <CC>`): it is a safety and a
6 GHz/DFS-correctness control, not a place to seek extra channels.

**Lock down module loading and firmware.** Enable module signature enforcement
(`CONFIG_MODULE_SIG_FORCE`) and kernel **lockdown**, use Secure Boot, and keep
`linux-firmware` current — many Wi-Fi fixes ship as firmware. Restrict who can
put an interface into **monitor mode** or create interfaces: these need
`CAP_NET_ADMIN`; do not hand it out broadly.

**Trim build options** on a custom kernel: drop drivers you do not ship, and
unused modes. Keep `CONFIG_CFG80211_REQUIRE_SIGNED_REGDB` on so the regulatory
database cannot be swapped for a permissive one.

**Harden a soft-AP (hostapd):** `wpa=2` (or WPA3 `sae`), `ieee80211w=2` (PMF
required), `wps_state=0` (WPS off), a long random passphrase or 802.1X,
`disassoc_low_ack=1`, management-frame rate limiting, and `ignore_broadcast_ssid`
only as defense-in-depth (it is not real secrecy). PMF is what neutralizes the
deauth attacks of §18.

# 13. User Space: Supplicant, hostapd, NetworkManager, iwd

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

This is the full catalogue of command-line tools for working with Wi-Fi devices
on Linux, grouped by purpose. Each tool's dense command cheat-sheet (a *refcard*)
is in **Annex B**; this section says what each tool is for and when to reach for
it. Many need `CAP_NET_ADMIN` (root); the capture/injection tools of the last
group are for networks you own or are authorized to test.

## 15.1 Device, link and radio state

| Tool | Use | Refcard |
|---|---|---|
| **`iw`** | the primary **nl80211** front end — everything: `list`, `dev`, `link`, `station dump`, `scan`, `set type/channel/txpower/power_save`, `reg`, `event`. Replaces the legacy tools. | B.1 |
| **`ip`** (iproute2) | bring the interface up/down, addresses; the modern replacement for `ifconfig` | B.2 |
| **`rfkill`** | list and toggle soft/hard radio blocks (`block`/`unblock wifi`) | B.2 |
| **`iwconfig` / `iwlist` / `iwspy` / `iwpriv`** (WEXT) | the **legacy** Wireless Extensions tools; deprecated, cannot express WPA/HT/VHT/HE/mesh — use `iw` instead | — |
| **`wavemon`** | live ncurses signal/link/throughput dashboard for a managed interface | B.11 |
| **`ethtool -i`**, **`lspci -k`**, **`lsusb`**, **`readlink /sys/class/net/wlan0/device/driver`** | identify the chipset, driver and firmware version | — |

## 15.2 Connecting (station)

| Tool | Use | Refcard |
|---|---|---|
| **`wpa_supplicant`** | the station daemon: WPA2/WPA3-SAE, 802.1X/EAP, roaming; configured by `*.conf` | B.3 |
| **`wpa_cli`** | interactive/scriptable control of `wpa_supplicant`: `status`, `scan`, `select_network`, `reconfigure`, `roam` | B.3 |
| **`wpa_passphrase`** | generate a hashed PSK network block for the config | B.3 |
| **`iwd` / `iwctl`** | Intel's lean supplicant and its control client (`station … scan/connect`, `known-networks`) | B.4 |
| **`iwmon`** | live monitor of iwd's nl80211 traffic | B.4 |
| **`nmcli` / `nmtui`** | NetworkManager CLI/TUI: list, connect, hotspot, MAC randomization, profiles | B.6 |
| **`dhclient` / `dhcpcd` / `systemd-networkd`** | obtain an IP once associated (iwd has a built-in DHCP client) | — |

## 15.3 Access point and regulatory

| Tool | Use | Refcard |
|---|---|---|
| **`hostapd`** | turn a radio into an AP / 802.1X authenticator; the `*.conf` defines band, security, PMF, WPS | B.5 |
| **`hostapd_cli`** | control a running AP: `status`, `all_sta`, `deauthenticate`, `chan_switch` | B.5 |
| **`iw reg` / `regdbdump`** | get/set the regulatory domain; dump the signed `regulatory.db` | B.7 |

## 15.4 Capture, decode and survey

| Tool | Use | Refcard |
|---|---|---|
| **`tcpdump`** | live capture with 802.11/radiotap headers on a monitor interface; `type/subtype` filters | B.8 |
| **`tshark` / Wireshark** | capture and deep-decode: `wlan.*`/`radiotap.*`/`eapol` display filters, handshake inspection | B.8 |
| **`horst`** | lightweight ncurses 802.11 analyzer (frame types, nodes, channels) | B.11 |
| **`kismet`** | passive wardriving **and** a standing WIDS sensor (channel hopping, logging, alerts, web UI) | B.11 |

## 15.5 Security testing and WIDS (authorized use only)

| Tool | Use | Refcard |
|---|---|---|
| **aircrack-ng suite** (`airmon-ng`, `airodump-ng`, `aireplay-ng`, `aircrack-ng`) | monitor capture, injection/deauth, handshake capture, offline WEP/WPA crack | B.9 |
| **`hcxdumptool` / `hcxtools`** | capture PMKID/handshakes and convert to hashcat format | B.10 |
| **`hashcat` / `john`** | offline cracking of captured handshakes/PMKID (mode 22000) | B.10 |
| **`bettercap`** | scriptable recon/attack framework (`wifi.recon`, `wifi.deauth`) | B.11 |
| **`mdk4`** | stress/attack generator (beacon/deauth/auth floods) to test your own WIDS | B.11 |
| **`wifiphisher` / `hostapd-wpe` / `eaphammer`** | rogue-AP, evil-twin and enterprise-credential testing | — |
| **Scapy** (`scapy.layers.dot11`) | Python: craft/parse/inject any 802.11 frame on a monitor interface | B.12 |

## 15.6 Virtual and test

| Tool | Use |
|---|---|
| **`mac80211_hwsim`** | kernel module creating virtual radios to test the whole stack, `hostapd` and `wpa_supplicant`, with no hardware or RF (`modprobe mac80211_hwsim radios=2`) |
| **`virt_wifi`** | present an existing network as a fake Wi-Fi device (containers/VMs) |

The project's own scripts — `wifi-recon.sh`, `wifi-audit.sh`, `wifi-ids.sh`,
`wifi-monitor.py` — build on these and are listed in Chapter 21.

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

## 17.1 Monitor mode

An ordinary station interface (`managed`) hands the host only frames addressed to
it, already decrypted and stripped of the 802.11 header. **Monitor mode** instead
delivers **every** 802.11 frame the radio hears on the tuned channel — management,
control and data, from all networks — each prefixed with a **radiotap** header of
radio metadata. It is how Wireshark, Kismet and the aircrack-ng suite see the air.

```sh
# Put a SoftMAC card into monitor mode (modern, without airmon-ng)
ip link set wlan0 down
iw dev wlan0 set type monitor
ip link set wlan0 up
iw dev wlan0 set channel 36 HT40+        # pick band/width
# or create a dedicated monitor vif beside the managed one:
iw dev wlan0 interface add mon0 type monitor
tcpdump -i mon0 -e -s0 type mgt subtype beacon
```

Whether this works, and whether the card can monitor *while associated*, depends
on the driver (SoftMAC ath9k/mt76/iwlwifi: yes; many FullMAC brcmfmac: no) and
the "valid interface combinations" from `iw list`.

## 17.2 The radiotap header

Each captured frame carries a radiotap header describing how it was received:
channel/frequency, signal (dBm), noise, rate or MCS, bandwidth, guard interval,
and the PHY type (legacy/HT/VHT/HE/EHT). This is where you read the PPDU
parameters of §4.4. Wireshark decodes it as the `radiotap` protocol; the
`Flags`, `Channel`, `Antenna signal` and `MCS`/`VHT`/`HE` fields are the useful
ones for a survey or a WIDS.

## 17.3 Packet injection

On a SoftMAC driver you can also **transmit** crafted 802.11 frames from a
monitor interface: build a radiotap header (to request a rate) plus the 802.11
frame, and write it to the monitor socket. mac80211 sends it on the air. This is
how test suites, `aireplay-ng` and Scapy inject.

What a standard card **cannot** do: it cannot bypass firmware/regulatory limits,
cannot easily transmit on channels its regdb forbids, and FullMAC cards usually
cannot inject at all. Injection is also how the deauth and handshake-forcing
attacks of §18 work — which is why **PMF** (§9.6) matters so much.

The injection capability per adapter is the single most important hardware fact
for Chapter 18-19: a card must support **monitor mode + injection** to be useful
for testing or a WIDS sensor (§19).

# 18. Wi-Fi Attacks and Intrusion Detection

The 802.11 management plane is unauthenticated by default, so most classic
attacks are cheap and loud — and therefore **detectable**. This chapter catalogs
the attack families and then shows what each looks like to a Linux host or
sensor, mapped in Figure 18.1.

![Figure 18.1: Wi-Fi attack classes, where each is observable, and the detection path](diagrams/ch18-ids-pipeline.svg)

## 18.1 A taxonomy of Wi-Fi attacks

**Availability — deauth, disassoc, jamming.**

| Attack | Mechanism | Detection hook |
|---|---|---|
| **Deauthentication flood** | spoof Deauth/Disassoc frames as the AP or client to drop stations (and force a handshake capture) | bursts of deauth/disassoc, often from a spoofed BSSID; **PMF** blocks it entirely |
| **Authentication / association flood** | exhaust an AP's client table | high new-association rate from many (often random) MACs |
| **RF jamming** | raw energy or CTS-flood to deny the channel | noise floor rises; no frames decode |
| **Beacon flood** | advertise hundreds of fake SSIDs (mdk3/mdk4) | implausible count of new BSSIDs on a channel |

**Rogue and impersonation.**

| Attack | Mechanism | Detection hook |
|---|---|---|
| **Evil twin / rogue AP** | stand up an AP cloning a legitimate SSID (and BSSID) to lure clients | a second BSSID/channel for a known SSID; signal/PHY anomalies |
| **KARMA / MANA** | answer every probe-request SSID so clients auto-join | one AP claiming many SSIDs; probe-response storm |
| **Captive-portal / credential phish** | evil twin + fake login (wifiphisher) | rogue AP + unexpected portal |
| **802.1X rogue authenticator (hostapd-wpe)** | capture EAP (MSCHAPv2) challenge/response for offline crack | rogue AP offering enterprise SSID |

**Confidentiality — key and handshake attacks.**

| Attack | Mechanism | Detection hook |
|---|---|---|
| **WPA(2) handshake capture + offline crack** | capture the 4-way handshake (often after a deauth), brute-force a weak PSK offline | the deauth burst that precedes it; SAE defeats the crack |
| **PMKID attack** | request the PMKID from message 1 — no client needed — then crack offline | association/EAPOL to the AP from an unknown client |
| **WEP cracking** | collect IVs (inject ARP to speed it) and recover the static key | huge frame/injection volume; WEP itself is the finding |
| **KRACK (2017)** | force nonce reuse by replaying handshake message 3 | patched clients/APs immune; retransmitted msg-3 pattern |
| **FragAttacks (2021)** | aggregation/fragmentation design and implementation flaws | patched stacks immune |
| **Kr00k (2020)** | some chips encrypt with an all-zero key after disassoc | firmware/driver fix; vendor-specific |

**Setup and downgrade.**

| Attack | Mechanism | Detection hook |
|---|---|---|
| **WPS PIN (Reaver / Pixie-Dust)** | brute-force the 8-digit PIN (effective keyspace tiny) | repeated WPS EAP exchanges; disable WPS |
| **Security downgrade** | force a mixed WPA2/WPA3 or OWE-transition client onto the weaker mode | RSN element advertising weaker AKM than expected |
| **Dragonblood (2019)** | timing/side-channel on early SAE implementations | patched hostapd/wpa_supplicant immune |

## 18.2 Detecting intrusions on Linux

You cannot see a purely passive sniffer, and off-channel attacks you are not
listening to. What you *can* detect, on the host or with a monitor-mode sensor,
is the **active** footprint, from three sources:

| Source | Sees |
|---|---|
| **nl80211 events** (`iw event`, or a netlink listener) | your own interface's deauth/disassoc (with reason code), connect/roam, scan results — the host-side view |
| **Monitor-mode capture** (radiotap) | all management frames on a channel: deauth floods, beacon floods, rogue SSIDs/BSSIDs, association storms, WPS exchanges |
| **Scan comparison** | repeated `iw scan` compared against a baseline: new BSSIDs for known SSIDs (evil twin), channel/security changes |

**Signatures worth alerting on**, mapped to §18.1:

- **Deauth/disassoc flood** — more than a few deauth/disassoc frames per second
  on a channel, especially spoofing a known BSSID; the classic precursor to a
  handshake capture. (On a PMF network these should essentially never appear
  unprotected.)
- **Evil twin** — a known SSID appearing on a **second BSSID**, a different
  channel, or with a changed RSN/security element or signal signature.
- **Beacon/SSID flood** — an implausible number of distinct SSIDs/BSSIDs from one
  radio.
- **Association/auth flood** — a surge of new, often randomized, client MACs.
- **WPS brute force** — repeated WPS registrar exchanges.
- **Rogue enterprise AP** — an unexpected AP offering your 802.1X SSID.

Two small, dependency-light detectors implement these. `wifi-ids.sh` runs a
monitor interface and flags deauth floods, beacon floods and rogue-SSID churn
from live capture; `wifi-monitor.py` watches `nl80211` scan results over netlink
and raises evil-twin and security-downgrade alerts by comparing against a
baseline. Both are in Chapter 21 and pipe to `logger`/journald or a SIEM.

**Using a monitor card as a WIDS sensor.** A dedicated adapter in monitor mode,
hopping channels, turns the capture tools of §19 into a wireless
intrusion-detection sensor: log beacons/deauths per channel and alert on the
signatures above. Kismet does this out of the box and is the pragmatic choice
for a standing sensor.

**Limits and the real fix.** Detection is best-effort and evadable. The durable
defenses are structural: **WPA3 + PMF required** (kills deauth and offline PSK
cracking), **WPS disabled**, **strong/▁random PSK or 802.1X**, **patched
kernel/driver/firmware** (KRACK, FragAttacks, Kr00k), and **MAC randomization**
on clients. Detect what remains; prevent the rest (§12).

# 19. Capture and Injection Tooling

**Host-side, any card:** `iw`, `tcpdump`/`tshark`/Wireshark (decode, radiotap),
`iw event` (nl80211 events), `nl80211` from your own code (Chapter 21). These see
what the driver surfaces.

**Monitor + injection (needs a capable SoftMAC adapter):**

| Tool / suite | Role |
|---|---|
| **aircrack-ng** (`airmon-ng`, `airodump-ng`, `aireplay-ng`, `aircrack-ng`) | the classic suite: monitor capture, deauth/replay injection, handshake capture, WEP/WPA offline crack |
| **hcxdumptool / hcxtools** | capture PMKID and handshakes, convert to hashcat format |
| **hashcat / john** | offline cracking of captured handshakes/PMKID (modes 22000/22001) |
| **Kismet** | passive wardriving and a standing **WIDS** sensor; channel hopping, logging, alerts |
| **bettercap** (`wifi.recon`, `wifi.deauth`, `wifi.assoc`) | scriptable recon and attack framework |
| **Scapy** (`scapy.layers.dot11`) | Python: craft/parse any 802.11 frame; inject via a monitor interface |
| **mdk4** | stress/attack tool: beacon/deauth/auth floods (for testing your own WIDS) |
| **hostapd-wpe**, **wifiphisher**, **eaphammer** | rogue-AP / evil-twin / enterprise-credential testing frameworks |
| **nexmon** | patch Broadcom (brcmfmac) firmware to add monitor/injection on otherwise-limited chips (incl. Raspberry Pi) |
| **horst**, **wavemon** | lightweight live link/air statistics |

**Hardware matters more than software.** The limiting factor is the adapter: it
must support **monitor mode and injection** on the bands you need. Well-supported
chipsets include Atheros `ath9k` (the reference), MediaTek `mt76` (mt7921/mt7612),
and some Realtek `rtw88`/`rtl8xxxu`; many FullMAC Broadcom/Intel laptop cards
monitor poorly and inject not at all (nexmon can help on some Broadcom).

**Software modules/libraries:** Scapy `dot11` layer, `libnl`/`nl80211` from C
(Chapter 21), the Python `pyric`/`pywifi` helpers, Wireshark Lua dissectors, and
`mac80211_hwsim` to test tools against virtual radios with no hardware or RF.

::: note
Everything in §17–19 is dual-use: the same monitor-capable adapters and tools
test and defend your own networks and run the WIDS sensors of §18. Use them only
on networks you own or are authorized to assess.
:::

# 20. Debugging and Testing

| Technique | How |
|---|---|
| Live link state | `iw dev wlan0 link`, `iw dev wlan0 station dump`, `wavemon` |
| nl80211 events | `iw event -f -t` (deauth reasons, roams, scan done, regulatory) |
| Driver/firmware messages | `dmesg -w`, `journalctl -k -f`; `ethtool -i wlan0` for versions |
| Supplicant debug | `wpa_supplicant -dd -i wlan0 -c ...`; `wpa_cli status verbose`; iwd `iwmon` |
| mac80211 tracing | `trace-cmd record -e mac80211 -e cfg80211`; `/sys/kernel/debug/ieee80211/phy0/` |
| Regulatory | `iw reg get`; `dmesg | grep -i regulatory`; check `CONFIG_CFG80211_...` |
| No hardware | `modprobe mac80211_hwsim radios=2` creates virtual radios to test the whole stack, hostapd and wpa_supplicant with no RF (§22) |
| Capture | monitor mode + `tcpdump -i mon0 -e` / Wireshark; decode radiotap and `wlan` |

Common problems: a card stuck **rfkill**-blocked (`rfkill list`), a **regulatory**
domain hiding channels (`iw reg set`), **DFS** CAC delays before an AP beacons,
**firmware** missing (`dmesg` shows `firmware: failed to load`), and power-save
causing latency (`iw dev wlan0 set power_save off`).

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

Dense cheat-sheets for the tools of Chapter 15. Placeholders: `wlan0` a managed
interface, `mon0` a monitor interface, `phy0` the wiphy, `CC` an ISO country.
Commands that capture, inject or deauthenticate are for networks you own or may
test; several need root.

## B.1 `iw` (the nl80211 front end)

```text
iw list                                 # all capabilities of all wiphys
iw phy phy0 info                        # bands, channels, HT/VHT/HE/EHT, modes, combos
iw dev                                  # interfaces and their config
iw dev wlan0 info                       # type, channel, txpower, MAC
iw dev wlan0 link                       # current BSS: SSID, signal, bitrate
iw dev wlan0 station dump               # per-peer rate/MCS/signal/throughput
iw dev wlan0 scan                       # active scan (needs root/up)
iw dev wlan0 scan | grep -E 'SSID|signal|freq'
iw dev wlan0 set type monitor           # monitor mode (iface down first)
iw dev wlan0 set channel 36 HT40+       # tune channel/width
iw dev wlan0 interface add mon0 type monitor   # add a monitor vif
iw dev wlan0 set power_save off         # disable PS (latency)
iw dev wlan0 set txpower fixed 1500     # 15 dBm (regdb permitting)
iw reg get                              # current regulatory domain
iw reg set DE                           # set domain
iw event -f -t                          # live nl80211 events (deauth, roam, scan)
iw dev wlan0 connect "SSID"             # open-network connect (no WPA)
iw dev wlan0 disconnect
```

## B.2 `ip` / `rfkill` (link and radio state)

```text
ip link set wlan0 up|down               # bring the interface up/down
ip addr show wlan0                      # addresses
rfkill list                             # all radios and soft/hard block state
rfkill block wifi    / rfkill unblock wifi
iw dev wlan0 del     / iw phy phy0 interface add wlan0 type managed
```

## B.3 `wpa_supplicant` / `wpa_cli` (station)

```text
wpa_passphrase "SSID" "pass" >> wpa.conf        # make a network block (hashes PSK)
wpa_supplicant -B -i wlan0 -c /etc/wpa_supplicant/wlan0.conf
wpa_supplicant -dd -i wlan0 -c wlan0.conf        # foreground debug
wpa_cli -i wlan0 status [verbose]                # state, BSSID, key_mgmt, ip
wpa_cli -i wlan0 scan ; wpa_cli -i wlan0 scan_results
wpa_cli -i wlan0 list_networks / select_network N / enable_network N
wpa_cli -i wlan0 reconfigure                     # reload the .conf
wpa_cli -i wlan0 roam <BSSID> / bssid <id> <BSSID>
wpa_cli -i wlan0 reassociate / disconnect / terminate
```

## B.4 `iwd` / `iwctl` (alternative supplicant)

```text
iwctl                                   # interactive shell
iwctl station wlan0 scan
iwctl station wlan0 get-networks
iwctl station wlan0 connect "SSID"      # prompts for passphrase
iwctl station wlan0 show                # state, signal, security
iwctl station wlan0 disconnect
iwctl known-networks list / forget "SSID"
iwctl device wlan0 set-property Powered on
iwmon                                   # live iwd/nl80211 monitor
```

## B.5 `hostapd` / `hostapd_cli` (access point)

```text
hostapd /etc/hostapd/hostapd.conf        # run in foreground
hostapd -dd /etc/hostapd/hostapd.conf    # debug
hostapd_cli status                       # AP state, channel, clients
hostapd_cli all_sta                      # associated stations and their rates
hostapd_cli list_sta
hostapd_cli deauthenticate <MAC>         # drop a station
hostapd_cli wps_pbc / wps_pin            # (disable WPS in production: wps_state=0)
hostapd_cli -i wlan0 chan_switch 5 5200  # CSA to another channel
```

## B.6 `nmcli` / `nmtui` (NetworkManager)

```text
nmcli radio wifi on|off
nmcli dev wifi list [--rescan yes]       # visible APs: SSID, signal, security, chan
nmcli dev wifi connect "SSID" password "pass"
nmcli --ask dev wifi connect "SSID"      # prompt (also for 802.1X)
nmcli dev wifi hotspot ifname wlan0 ssid AP password "pass"   # quick soft-AP
nmcli con show / con up <name> / con down <name>
nmcli con modify <name> wifi.cloned-mac-address random        # MAC randomization
nmcli -f ALL dev wifi list               # all columns
nmcli dev wifi rescan
```

## B.7 Regulatory and capabilities

```text
iw reg get / iw reg set CC
cat /sys/module/cfg80211/parameters/*    # module params
iw list | sed -n '/Frequencies/,/valid interface/p'   # channels + DFS flags
iw phy phy0 channels                     # per-channel allowed/DFS/power
regdbdump /lib/firmware/regulatory.db    # dump the signed regdb
```

## B.8 Capture and decode (`tcpdump` / `tshark` / Wireshark)

```text
tcpdump -i mon0 -e -s0                        # live, with radiotap/802.11 headers
tcpdump -i mon0 type mgt subtype beacon       # beacons only
tcpdump -i mon0 type mgt subtype deauth       # deauth frames
tcpdump -i mon0 -w capture.pcap               # to file
tshark -i mon0 -Y 'wlan.fc.type_subtype==0x0c'            # deauth (display filter)
tshark -i mon0 -Y 'wlan.fc.type_subtype==0x08' -T fields \
       -e wlan.ssid -e wlan.bssid -e radiotap.dbm_antsignal   # beacon survey
tshark -r capture.pcap -Y 'eapol'             # 4-way handshake frames
# Useful Wireshark display filters:
#   wlan.fc.type==0 (mgmt)  wlan.fc.type==1 (ctrl)  wlan.fc.type==2 (data)
#   wlan.sa / wlan.da / wlan.bssid == aa:bb:...     wlan.ssid == "Name"
#   wlan.fc.type_subtype==0x04 (probe req)  ==0x05 (probe resp)
#   eapol    wlan_rsna_eapol.keydes.msgnr == 1..4
```

## B.9 aircrack-ng suite (testing your own networks)

```text
airmon-ng start wlan0                    # create a monitor vif (kills interferers)
airmon-ng check kill                     # stop NM/wpa_supplicant first
airodump-ng mon0                         # survey: BSSIDs, channels, clients, WPA
airodump-ng -c 36 --bssid <AP> -w cap mon0     # capture a handshake on one AP
aireplay-ng --deauth 5 -a <AP> -c <STA> mon0   # (test) deauth to force handshake
aireplay-ng --test mon0                  # injection capability test
aircrack-ng -w wordlist cap-01.cap       # offline PSK crack of a captured handshake
airmon-ng stop mon0
```

## B.10 PMKID/handshake + cracking (`hcxtools`, `hashcat`)

```text
hcxdumptool -i mon0 -o dump.pcapng --enable_status=1     # capture PMKID/handshake
hcxpcapngtool -o hash.hc22000 dump.pcapng                # convert to hashcat format
hashcat -m 22000 hash.hc22000 wordlist.txt               # offline crack (22000)
hashcat -m 22000 hash.hc22000 -a 3 '?d?d?d?d?d?d?d?d'     # mask attack
```

## B.11 WIDS / recon (`kismet`, `bettercap`, `mdk4`)

```text
kismet -c mon0                           # passive survey + WIDS; web UI on :2501
bettercap -iface wlan0 -eval "wifi.recon on; wifi.show"   # scriptable recon
#   bettercap> wifi.recon.channel 1,6,11
#   bettercap> wifi.deauth <BSSID>       # (authorized testing only)
mdk4 mon0 b -c 6                          # beacon flood (test your WIDS)
mdk4 mon0 d -B <BSSID>                    # deauth/amok (test; PMF defeats it)
horst -i mon0                            # live ncurses air statistics
wavemon -i wlan0                         # live signal/link dashboard
```

## B.12 Scapy 802.11 (Python, craft/sniff)

```text
from scapy.all import *
sniff(iface="mon0", prn=lambda p: p.summary(),
      lfilter=lambda p: p.haslayer(Dot11Beacon))
# read SSIDs from beacons:
sniff(iface="mon0", prn=lambda p: p[Dot11Elt].info if p.haslayer(Dot11Beacon) else None)
# detect deauth:
sniff(iface="mon0", lfilter=lambda p: p.haslayer(Dot11Deauth), prn=lambda p: p.summary())
```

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
