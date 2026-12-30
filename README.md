# The Linux Wi-Fi Stack: Internals, Drivers, Security, and Embedded Integration

An advanced technical presentation and hands-on training for embedded Linux, cybersecurity, and DevSecOps engineers: 27 modules, 549 slides with speaker notes, 29 labs, 68 diagrams, and 20 illustrations, all from Markdown sources. It includes a firmware internals and reverse-engineering track (Part VII, Modules 25-27) and a runnable firmware-analysis toolkit under `tools/firmware-re/`.

Everything is built from the Markdown sources. Read the sources directly, or build the PDFs with `make course` (see Quick start). `make course` produces a single deliverable, `dist/wifi-course-complete.pdf`: the full course handbook (every slide with its speaker notes, all 29 labs, and the appendices) followed by the reference handbook, in one file.

| Read | PDF | Source |
|---|---|---|
| **Everything, in one file:** course handbook (slides with notes, labs, appendices) + reference handbook | [wifi-course-complete.pdf](dist/wifi-course-complete.pdf) | [presentation/](presentation/), [labs/](labs/), [appendices/](appendices/), [docs/wifi-stack-linux.md](docs/wifi-stack-linux.md) |

The single deliverable is assembled from parts that `make course` also renders into `build/` on their own, should you want one by itself: the 16:9 slides deck (`build/wifi-course-slides.pdf`), the A4 handbook (`build/wifi-course-handbook-a4.pdf`), the one-hour talk subset (`build/wifi-course-talk.pdf`, slides tagged `{.talk}`), and the standalone reference handbook ([docs/wifi-stack-linux.pdf](docs/wifi-stack-linux.pdf), 23 chapters with examples in six languages).

## Quick start

```sh
make course-pdf-image      # PDF tools: Pandoc, Graphviz, mermaid-cli, WeasyPrint
make course                # check everything, then build the PDFs into dist/

make course-image          # lab image: Linux 7.3 debug kernel, hostap 2.12.2, tracing tools
make course-labs LABS="L04 L08"            # run two labs and their checks
labs/common/lab-run.sh L08 shell           # work in the VM by hand

make course-clean-docker   # remove both images when you are done
```

The labs run in a virtual machine with simulated radios. Nothing touches the host's Wi-Fi, and no frame reaches the air.

## Contents

- [Quick start](#quick-start)
- [1. Scope and objectives](#1-scope-and-objectives)
- [2. Technical baseline](#2-technical-baseline)
- [3. Architecture at a glance](#3-architecture-at-a-glance)
- [4. Course map](#4-course-map)
- [5. Detailed outline](#5-detailed-outline)
- [6. Labs](#6-labs)
- [7. Diagrams and illustrations](#7-diagrams-and-illustrations)
- [8. Repository layout](#8-repository-layout)
- [9. PDF converter specification](#9-pdf-converter-specification)
- [10. Writing rules](#10-writing-rules)
- [11. Verification register](#11-verification-register)
- [12. Production roadmap](#12-production-roadmap)
- [13. Appendices](#13-appendices)
- [14. References](#14-references)
- [Reference handbook](#reference-handbook)

## 1. Scope and objectives

### What the course covers

The course follows a frame through every layer: application, network stack, mac80211, driver, firmware, and air, then back. It covers the control plane from wpa_supplicant to the radio, driver development, protocol security, and shipping Wi-Fi in an embedded product.

### Learning objectives

After the course, an engineer can:

- Name the component responsible for a given Wi-Fi behavior, and find its source code.
- Read an 802.11 capture and relate each frame to a kernel or user-space event.
- Trace a packet through the mac80211 transmit and receive paths.
- Write an nl80211 client, a minimal cfg80211 driver, and a minimal mac80211 driver.
- Explain Multi-Link Operation (MLO) and its effect on kernel data structures.
- Configure and audit WPA3-Personal, WPA3-Enterprise, Enhanced Open, and management frame protection.
- Assess the attack surface of a Wi-Fi product, from the parser to the firmware.
- Diagnose association, roaming, throughput, latency, and power problems with evidence.
- Integrate a Wi-Fi module on a custom board: power sequencing, device tree, firmware, calibration, and regulatory data.
- Run Wi-Fi regression tests in CI without radio hardware.

### Prerequisites

| Topic | Expected level |
|---|---|
| C and kernel modules | Can build, load, and debug an out-of-tree module |
| Linux networking | Comfortable with net_device, sk_buff, NAPI, and network namespaces |
| Embedded Linux | Can edit a device tree and build an image with Yocto or Buildroot |
| Cryptography | Understands symmetric encryption, MICs, Diffie-Hellman, and certificates |
| 802.11 | None required; Modules 2 and 3 cover what is needed |

### Out of scope

- RF hardware design, antenna design, and PHY signal-processing implementation
- Wi-Fi controllers and enterprise WLAN design
- Vendor SDK stacks, except where they are compared with upstream
- Attack tooling against third-party networks; every security lab runs on an isolated or simulated radio

## 2. Technical baseline

| Component | Reference | Notes |
|---|---|---|
| Kernel, reference | 7.3 (labs: 7.3.11) | Stable; not listed as a long-term release on December 29, 2026 |
| Kernel, newest covered | 7.4 | Released on December 20, 2026 |
| Kernel, oldest covered | 6.1 LTS | Differences appear in "On older kernels" callouts |
| hostapd / wpa_supplicant | 2.12 (labs: 2.12.2) | 2.12 released on August 7, 2026; 2.12.1 and 2.12.2 (December 2026) fix security bugs |
| iwd, iw, wireless-regdb | Version pinned in the lab image | See `labs/common/Dockerfile`; pinned sources in `labs/versions.lock` |
| Standard | IEEE 802.11-2024 and 802.11be-2024 | 802.11bn (Wi-Fi 8) is treated as a draft |
| Simulated radio | `mac80211_hwsim` | Required for all core labs |
| Physical radio | One SoftMAC USB or PCIe adapter with an in-tree driver | Needed for selected steps only |

### Kernel compatibility matrix

The full matrix is in [Appendix B](appendices/B-kernel-compatibility.md).

| Area | Why the version matters |
|---|---|
| MLO | Data structures arrived over several releases; 6.1 has only early groundwork |
| Locking | Work moved from several mac80211 mutexes to the wiphy mutex and wiphy_work |
| Transmit queues | The push path (.tx) and the pull path (.wake_tx_queue) coexisted for years |
| Multi-radio wiphy | One wiphy can describe several radios; introduced in 6.11 |
| Channel definition | Puncturing moved into struct cfg80211_chan_def |
| Wi-Fi 8 (UHR) | Initial cfg80211 and mac80211 support appeared in 7.0 and is still evolving |

## 3. Architecture at a glance

The two diagrams below set the vocabulary of the course. The detailed versions are [D01](diagrams/) and [D09](diagrams/).

### Layered view

```mermaid
flowchart TB
  subgraph US["User space"]
    NM["NetworkManager / systemd-networkd / ConnMan"]
    WS["wpa_supplicant / iwd"]
    HA["hostapd"]
    IW["iw"]
    AP["Applications"]
  end
  subgraph KS["Kernel"]
    NL["nl80211 (generic netlink)"]
    CF["cfg80211"]
    NS["Network stack"]
    MA["mac80211 (SoftMAC)"]
    SD["SoftMAC driver"]
    FD["FullMAC driver"]
  end
  subgraph HW["Hardware"]
    FW["Device firmware"]
    RF["Baseband and radio"]
  end
  NM --> WS
  WS --> NL
  HA --> NL
  IW --> NL
  AP --> NS
  NL --> CF
  CF -->|cfg80211_ops| MA
  CF -->|cfg80211_ops| FD
  NS -->|data| MA
  NS -->|data| FD
  MA -->|ieee80211_ops| SD
  SD --> FW
  FD --> FW
  FW --> RF
```

### Core objects

```mermaid
classDiagram
  cfg80211_registered_device "1" *-- "1" wiphy
  wiphy "1" o-- "*" wireless_dev
  wireless_dev "1" --> "0..1" net_device
  wiphy "1" *-- "1" ieee80211_local
  ieee80211_local "1" *-- "1" ieee80211_hw
  ieee80211_local "1" o-- "*" ieee80211_sub_if_data
  ieee80211_sub_if_data "1" *-- "1" wireless_dev
  ieee80211_sub_if_data "1" *-- "1..*" ieee80211_link_data
  ieee80211_sub_if_data "1" o-- "*" sta_info
  sta_info "1" *-- "1..*" link_sta_info
```

## 4. Course map

The core course (Parts I-VI, Modules 1-24) lasts five days at seven teaching hours a day. Part VII (Modules 25-27, firmware internals and reverse engineering) adds a standalone day-and-a-half track that can be taught on its own. Durations include labs.

| # | Module | Part | Day | Minutes | Slides | Labs |
|---|---|---|---|---|---|---|
| 1 | Stack overview and history | I | 1 | 60 | 15 | L01 |
| 2 | Radio and PHY for software engineers | I | 1 | 90 | 22 | L02 |
| 3 | The 802.11 MAC and its frames | I | 1 | 120 | 27 | L03 |
| 4 | Lab environment and first capture | I | 1 | 60 | 12 | L04 |
| 5 | Kernel architecture and object model | II | 1 | 90 | 21 | L05 |
| 6 | cfg80211 and nl80211 | II | 2 | 120 | 25 | L06 |
| 7 | mac80211 control plane | II | 2 | 120 | 26 | L07 |
| 8 | Transmit path | II | 2 | 105 | 23 | L08 |
| 9 | Receive path | II | 2 | 75 | 17 | L09 |
| 10 | QoS, queues, and airtime | III | 3 | 75 | 17 | L10 |
| 11 | Rate control and aggregation | III | 3 | 60 | 13 | - |
| 12 | Wi-Fi 7 MLO and the road to Wi-Fi 8 | III | 3 | 105 | 25 | L11 |
| 13 | Power management | III | 3 | 60 | 14 | L12 |
| 14 | Regulatory, DFS, and 6 GHz | III | 3 | 60 | 16 | L13 |
| 15 | AP, mesh, P2P, and Wi-Fi Aware | III | 3 | 60 | 14 | L14 |
| 16 | Driver architecture and firmware | IV | 4 | 75 | 20 | - |
| 17 | Writing a Wi-Fi driver | IV | 4 | 135 | 19 | L15, L16 |
| 18 | User-space daemons | V | 4 | 90 | 20 | L17 |
| 19 | Wi-Fi security protocols | V | 4 | 120 | 28 | L18 |
| 20 | Attack surface and hardening | V | 5 | 105 | 22 | L19 |
| 21 | Debugging and observability | VI | 5 | 105 | 20 | L20 |
| 22 | Performance engineering | VI | 5 | 60 | 13 | L21 |
| 23 | Embedded integration and compliance | VI | 5 | 90 | 20 | L22 |
| 24 | Testing, fuzzing, CI, and upstreaming | VI | 5 | 60 | 12 | L23 |
| 25 | Wi-Fi firmware internals | VII | 6 | 150 | 28 | L24, L25 |
| 26 | Firmware reverse engineering: the interface | VII | 6 | 180 | 30 | L26, L27 |
| 27 | Firmware reverse engineering: static and dynamic | VII | 7 | 180 | 30 | L28, L29 |
|  | Total |  |  | 2610 | 549 | 27 modules |

### Parts

| Part | Theme | Modules |
|---|---|---|
| I | Foundations | 1-4 |
| II | Core kernel internals | 5-9 |
| III | Advanced MAC features | 10-15 |
| IV | Drivers and firmware | 16-17 |
| V | User space and security | 18-20 |
| VI | Engineering and production | 21-24 |
| VII | Firmware and reverse engineering | 25-27 |

### Shorter tracks

| Track | Duration | Modules |
|---|---|---|
| Conference talk | 60 minutes | Condensed 1, 5, 8, 12, 20; no labs |
| Kernel and driver | 3 days | 1, 3-9, 12, 16, 17, 21 |
| Security and DevSecOps | 2 days | 1, 3, 4, 6, 18-20, 24 |
| Embedded product integration | 2 days | 1, 4, 13, 14, 16, 18, 21-23 |
| Firmware and reverse engineering | 1.5 days | 1, 3, 16, 25, 26, 27 |

Shorter tracks use reduced lab sets. The [trainer guide](trainer/README.md) gives the exact timing.

## 5. Detailed outline

Each diagram has an ID starting with D, and each illustration an ID starting with I.

### Part I: Foundations

#### Module 1. Stack overview and history

*Key question: Which component owns which decision?*

- **1.1** Actors: radio, firmware, driver, mac80211, cfg80211, nl80211, supplicant, network manager
- **1.2** Control plane, management plane, and data plane
- **1.3** FullMAC and SoftMAC: where the MLME runs, and what it means for debugging and patching
- **1.4** History: Wireless Extensions, softmac forks, mac80211, cfg80211, nl80211
- **1.5** What remains of Wireless Extensions, and why iwconfig should not appear in a new product
- **1.6** Source tree tour: net/wireless/, net/mac80211/, drivers/net/wireless/, include/net/, include/uapi/linux/nl80211.h
- **1.7** Development process: wireless and wireless-next trees, the linux-wireless list, relation to net-next
- **1.8** Neighboring subsystems: rfkill, crypto, firmware loader, MMC/SDIO, USB, PCI, MHI, LEDs, thermal

Diagrams: D01 layered architecture (component); D02 FullMAC and SoftMAC split (component)  
Illustrations: I01 timeline of the Linux wireless stack  
Lab: L01  

#### Module 2. Radio and PHY for software engineers

*Key question: Which physical constraints explain what the software does?*

- **2.1** Bands: 2.4, 5, 6 GHz, sub-1 GHz (S1G), and 60 GHz; propagation and use
- **2.2** Channels, center frequencies, widths from 20 to 320 MHz, primary channel, puncturing
- **2.3** dBm, RSSI, noise floor, SNR, link budget; why RSSI alone is a poor quality metric
- **2.4** OFDM, subcarriers, guard interval, modulation, and coding
- **2.5** MIMO, spatial streams, beamforming, MU-MIMO
- **2.6** OFDMA, resource units, and trigger frames
- **2.7** PHY generations: legacy, HT, VHT, HE, EHT, UHR; matching kernel names
- **2.8** PHY rate computation, worked example, and the gap between PHY rate and goodput
- **2.9** Airtime as the shared resource: preamble, contention, acknowledgment, and overhead
- **2.10** How the kernel models this: ieee80211_supported_band, ieee80211_channel, cfg80211_chan_def, rate_info

Diagrams: D03 channel definition objects (class)  
Illustrations: I02 channel map of the 2.4, 5, and 6 GHz bands; I03 OFDM and OFDMA resource grid; I04 airtime breakdown of one exchange  
Lab: L02  

#### Module 3. The 802.11 MAC and its frames

*Key question: What happens on the air before the first IP packet?*

- **3.1** BSS, ESS, SSID, BSSID, station, AP, distribution system
- **3.2** Frame format: frame control, duration, addresses, sequence control, QoS control, HT control, FCS
- **3.3** The four address fields, ToDS/FromDS, and 4-address (WDS) mode
- **3.4** Management, control, data, and extension frames
- **3.5** Information elements: TLV format, extended IDs, fragmentation, multi-link element
- **3.6** Medium access: CSMA/CA, interframe spaces, backoff, NAV, RTS/CTS, hidden node
- **3.7** EDCA access categories and TXOP
- **3.8** Scanning: passive, active, 6 GHz discovery with preferred scanning channels and reduced neighbor reports
- **3.9** Authentication, association, 4-way handshake, data
- **3.10** Acknowledgment, retry, duplicate detection, fragmentation, A-MSDU, A-MPDU, Block Ack
- **3.11** Roaming: 802.11r, 802.11k, and 802.11v
- **3.12** Client MAC randomization and its limits

Diagrams: D04 802.11 station state machine (state); D05 scan to first data frame (sequence); D06 EDCA channel access (activity)  
Illustrations: I05 annotated 802.11 frame; I06 address field usage in the four DS cases  
Lab: L03  

#### Module 4. Lab environment and first capture

*Key question: How can Wi-Fi be studied without a radio?*

- **4.1** `mac80211_hwsim`: what is real, what is simulated, and what it cannot show
- **4.2** One namespace per station: moving a phy with iw phy set netns
- **4.3** wmediumd: loss, path loss, and topology
- **4.4** Capturing: hwsim0, monitor interfaces, radiotap, nlmon
- **4.5** Decrypting your own lab traffic in Wireshark
- **4.6** Kernel build options for the course: debugfs, tracing, lockdep, KASAN, KUnit
- **4.7** Using a physical adapter: selection criteria and isolation rules

Diagrams: D07 lab topology with namespaces (deployment)  
Lab: L04  

### Part II: Core kernel internals

#### Module 5. Kernel architecture and object model

*Key question: Which structure represents what, and who protects it?*

- **5.1** Responsibilities of cfg80211 and mac80211
- **5.2** cfg80211 objects: cfg80211_registered_device, wiphy, wireless_dev, cfg80211_bss
- **5.3** mac80211 public objects: ieee80211_hw, ieee80211_vif, ieee80211_sta, ieee80211_txq, ieee80211_key_conf
- **5.4** mac80211 private objects: ieee80211_local, ieee80211_sub_if_data, ieee80211_link_data, sta_info
- **5.5** Embedding and container_of(): public and private views, driver private areas (drv_priv)
- **5.6** Interface types and interface combinations
- **5.7** Registration: ieee80211_alloc_hw(), ieee80211_register_hw(), wiphy_register()
- **5.8** Locking: RTNL, wiphy mutex, wiphy_work, RCU, and spinlocks in the data path
- **5.9** Contexts: process, softirq, NAPI, and what a callback may do in each
- **5.10** Object lifetime: station removal, RCU grace periods, use-after-free patterns

Diagrams: D08 cfg80211 objects (class); D09 mac80211 objects (class); D10 device registration (sequence); D11 lock hierarchy and contexts (component)  
Lab: L05  

#### Module 6. cfg80211 and nl80211

*Key question: How does a user-space request reach the driver?*

- **6.1** Generic netlink: family, commands, attributes, policies, multicast groups
- **6.2** nl80211 command groups: wiphy, interface, station, key, scan, connect, AP, regulatory
- **6.3** Request processing: policy validation, pre_doit hooks, locking, cfg80211_ops, rdev_* wrappers and tracepoints
- **6.4** Split wiphy dumps, message size limits, and extended ACK errors
- **6.5** Events: scan results, connect, disconnect, roam, CQM, regulatory change
- **6.6** Socket ownership, and what happens when the daemon dies
- **6.7** Two connection models: connect() for FullMAC, auth()/assoc() for SoftMAC; the cfg80211 SME
- **6.8** BSS table: lookup, reference counting, expiry, hidden SSID, multiple BSSID
- **6.9** Capability advertising: feature flags, extended features, band capabilities, interface types
- **6.10** Vendor commands and testmode: legitimate use, risks, and upstream policy
- **6.11** Permissions: CAP_NET_ADMIN, user namespaces, exposure in containers
- **6.12** The YAML netlink specification and generated clients

Diagrams: D12 nl80211 request processing (sequence); D13 scan request and results (sequence); D14 BSS table objects (class)  
Source walk: net/wireless/nl80211.c, scan.c, sme.c, mlme.c, core.c  
Lab: L06  

#### Module 7. mac80211 control plane

*Key question: How does mac80211 turn a request into a connected station?*

- **7.1** Managed-mode MLME: ieee80211_mgd_auth(), ieee80211_mgd_assoc(), timers, retries
- **7.2** Management frame path to the MLME through the interface work queue
- **7.3** Element parsing, validation, and capability negotiation; downgrade when operation elements conflict
- **7.4** Station states: NOTEXIST, NONE, AUTH, ASSOC, AUTHORIZED, and drv_sta_state()
- **7.5** Channel contexts, reservation, and multi-channel operation
- **7.6** Hardware scan and software scan; off-channel operation and remain-on-channel
- **7.7** Beacon tracking, connection monitoring, beacon loss, probes
- **7.8** Channel switch announcements
- **7.9** Key installation, hardware offload, and software fallback
- **7.10** Configuration change notification: vif_cfg_changed(), link_info_changed()
- **7.11** Hardware restart and state reconfiguration after a firmware crash
- **7.12** Disconnection: reason codes, locally generated or received, cleanup order

Diagrams: D15 end-to-end WPA3 association across processes (sequence); D16 mac80211 station states (state); D17 hardware restart (sequence)  
Source walk: net/mac80211/mlme.c, sta_info.c, chan.c, scan.c, offchannel.c, util.c  
Lab: L07  

#### Module 8. Transmit path

*Key question: What happens between sendto() and the antenna?*

- **8.1** From socket to ndo_start_xmit; why Wi-Fi interfaces normally have no queue discipline of their own
- **8.2** ieee80211_subif_start_xmit(): station lookup, multicast handling, header conversion
- **8.3** Three routes: normal path, fast path (ieee80211_xmit_fast()), 802.3 encapsulation offload
- **8.4** TX handlers: early and late handlers, ordering, why encryption and sequence numbers come late
- **8.5** ieee80211_tx_info: control, driver, and status views of the same storage
- **8.6** Per-station, per-TID intermediate queues: ieee80211_txq, FQ, CoDel
- **8.7** Pull model: .wake_tx_queue(), ieee80211_tx_dequeue(), airtime scheduling hooks
- **8.8** Management frames, control port, and nullfunc frames
- **8.9** Encryption: hardware offload, IV generation, tailroom, software crypto
- **8.10** DMA descriptors and the driver boundary
- **8.11** TX status: ieee80211_tx_status_ext(), ACK reporting to sockets, rate feedback
- **8.12** Multicast and broadcast: DTIM buffering, low rates, multicast-to-unicast

Diagrams: D18 transmit path (activity); D19 pull-mode dequeue (sequence); D20 TX status life cycle (sequence)  
Illustrations: I07 sk_buff headroom and tailroom from 802.3 to 802.11  
Source walk: net/mac80211/tx.c, status.c, wpa.c, include/net/fq_impl.h  
Lab: L08  

#### Module 9. Receive path

*Key question: How does a received signal become a trusted Ethernet frame?*

- **9.1** Interrupt, NAPI, DMA ring, RX descriptor
- **9.2** ieee80211_rx_status: signal, rate, flags, link ID, decryption state
- **9.3** Entry points: ieee80211_rx_list(), ieee80211_rx_napi(), ieee80211_rx_irqsafe()
- **9.4** Monitor delivery and radiotap construction
- **9.5** Handler chain: duplicate check, reorder, decrypt, defragment, A-MSDU, data delivery
- **9.6** Fast RX and 802.3 decapsulation offload
- **9.7** Block Ack reorder buffer: window, timeout, head-of-line latency
- **9.8** Replay protection and per-TID packet number counters
- **9.9** Drop reasons and how to observe them
- **9.10** Delivery to the network stack: GRO, 802.1X port control, bridge, 4-address mode

Diagrams: D21 receive path (activity); D22 reorder buffer (sequence)  
Source walk: net/mac80211/rx.c, agg-rx.c, drop.h  
Lab: L09  

### Part III: Advanced MAC features

#### Module 10. QoS, queues, and airtime

*Key question: Why does one slow station hurt everyone, and how does Linux prevent it?*

- **10.1** The rate anomaly and bufferbloat in Wi-Fi
- **10.2** DSCP to user priority, TID, and access category; QoS Map
- **10.3** Fair queuing and CoDel inside mac80211
- **10.4** Airtime fairness: accounting, station weights, scheduling rounds
- **10.5** Airtime Queue Limits (AQL): estimating pending airtime, limits per access category
- **10.6** Firmware queues that the host cannot see
- **10.7** WMM admission control, stream classification, and mirrored streams
- **10.8** Tuning through debugfs, and which knobs are not a stable interface

Diagrams: D23 queuing stages and their limits (component); D24 airtime scheduler (activity)  
Illustrations: I08 throughput anomaly before and after airtime fairness  
Lab: L10  

#### Module 11. Rate control and aggregation

*Key question: Who chooses the rate, and on what evidence?*

- **11.1** Rate control in firmware and in the host
- **11.2** minstrel_ht: groups, sampling, EWMA, retry chains
- **11.3** Rate control API and ieee80211_sta_rates
- **11.4** A-MSDU and A-MPDU compared; limits and trade-offs
- **11.5** Block Ack session setup, teardown, and driver callbacks
- **11.6** Sounding, beamforming, and spatial-stream changes
- **11.7** Fixed rates: diagnostic use and pitfalls

Diagrams: D25 Block Ack session (state); D26 minstrel_ht feedback loop (activity)  

#### Module 12. Wi-Fi 7 MLO and the road to Wi-Fi 8

*Key question: What changes when one connection uses several links?*

- **12.1** 802.11be overview: 320 MHz, 4096-QAM, multiple resource units, puncturing
- **12.2** MLD, affiliated AP, affiliated station, MLD address, link address, link ID
- **12.3** Operating modes: STR, NSTR, EMLSR, EMLMR
- **12.4** Multi-link element, reduced neighbor report, and TID-to-link mapping
- **12.5** Multi-link association and one key hierarchy for several links; per-link group keys
- **12.6** Kernel model: ieee80211_link_data, link_sta_info, ieee80211_bss_conf, valid, active, and dormant links
- **12.7** nl80211 link attributes and multi-link station statistics
- **12.8** Address translation, sequence number space, and reorder across links
- **12.9** Link activation, link removal, and dynamic reconfiguration
- **12.10** Multi-radio wiphy and interface combinations
- **12.11** Practical support status by driver family and by daemon version
- **12.12** Wi-Fi 8 / 802.11bn (UHR): goals, draft status, and support merged since Linux 7.0

Diagrams: D27 MLD object model (class); D28 multi-link association (sequence); D29 link states (state)  
Illustrations: I09 STR, NSTR, and EMLSR timelines  
Lab: L11  

#### Module 13. Power management

*Key question: How does a station sleep without losing data?*

- **13.1** Legacy power save: TIM, DTIM, PS-Poll, nullfunc
- **13.2** U-APSD, WMM power save, and dynamic power save
- **13.3** Target Wake Time: individual and broadcast agreements
- **13.4** SMPS and link-level power save with MLO
- **13.5** AP-side buffering and station wake-up
- **13.6** System suspend: WoWLAN triggers, GTK rekey offload, ARP and NS offload, network detection
- **13.7** Runtime PM and bus power states: PCIe ASPM, SDIO, USB autosuspend
- **13.8** Measuring: current profile, wake-up reasons, latency cost

Diagrams: D30 power-save delivery (sequence); D31 suspend and WoWLAN resume (sequence)  
Illustrations: I10 current profile across DTIM periods  
Lab: L12  

#### Module 14. Regulatory, DFS, and 6 GHz

*Key question: Who decides which channel and power are legal?*

- **14.1** Regulatory domains, rules, flags, and world domain
- **14.2** regulatory.db: format, signature verification, trusted keys, loading order
- **14.3** Hints from the core, user, driver, and country element; intersection rules
- **14.4** Self-managed regulatory drivers and firmware-enforced limits
- **14.5** Transmit power: regulatory, SAR, antenna gain, hardware limits
- **14.6** DFS: channel availability check, in-service monitoring, non-occupancy period, background CAC
- **14.7** 6 GHz: low power indoor, standard power with AFC (including hostapd 2.12 support), very low power; EU and US differences
- **14.8** Product consequence: why a user-modifiable country code is a compliance issue

Diagrams: D32 regulatory hint processing (sequence); D33 DFS channel states (state)  
Lab: L13  

#### Module 15. AP, mesh, P2P, and Wi-Fi Aware

*Key question: What changes when Linux is not a simple station?*

- **15.1** AP mode: beacon ownership, start_ap(), beacon updates, station table
- **15.2** Multiple BSS, MBSSID advertisement, dynamic VLANs, client isolation
- **15.3** Bridging, 4-address stations, proxy ARP, and hardware flow offload
- **15.4** 802.11s mesh: peering, HWMP, forwarding, SAE/AMPE; relation to batman-adv
- **15.5** Wi-Fi Direct: discovery, group owner negotiation, P2P device interface
- **15.6** Wi-Fi Aware (NAN): clusters, discovery windows, data interfaces, and recent kernel APIs
- **15.7** Peer measurement and fine timing measurement
- **15.8** TDLS, IBSS, OCB, and S1G: status and use cases
- **15.9** Concurrent AP and station on one radio: single-channel constraint

Diagrams: D34 AP start and first client (sequence); D35 mesh path discovery (sequence)  
Lab: L14  

### Part IV: Drivers and firmware

#### Module 16. Driver architecture and firmware

*Key question: What should be known before choosing a Wi-Fi chip?*

- **16.1** Driver families: iwlwifi, ath9k, ath10k/ath11k/ath12k, mt76, rtw88/rtw89, brcmfmac, mwifiex
- **16.2** Comparison: SoftMAC or FullMAC, bus, modes, MLO, firmware license, upstream health
- **16.3** Bus layer: PCIe rings and MSI-X, USB URBs, SDIO function interrupts and block transfers, AHB and remote processors
- **16.4** Firmware command and event protocols
- **16.5** Firmware files: request_firmware(), naming, API versions, board data, NVRAM, calibration
- **16.6** Firmware crash, coredump through devcoredump, and recovery
- **16.7** Offloads: crypto, encapsulation, aggregation, scan, roaming, network acceleration
- **16.8** Bluetooth coexistence
- **16.9** Out-of-tree vendor drivers: maintenance cost and security debt
- **16.10** Chip selection checklist for a ten-year product

Diagrams: D36 generic PCIe SoftMAC driver (component); D37 firmware load and boot (sequence); D38 firmware crash and recovery (state)  
Illustrations: I11 annotated Wi-Fi/Bluetooth combo module  

#### Module 17. Writing a Wi-Fi driver

*Key question: What is the smallest driver that works, and what does production add?*

- **17.1** Minimal cfg80211 FullMAC driver: wiphy_new(), bands, cfg80211_ops, net_device
- **17.2** Reporting fake scan results and a successful connection
- **17.3** Minimal mac80211 driver: mandatory ieee80211_ops, capabilities, software crypto
- **17.4** Data path between two virtual radios: TX queue, RX injection, TX status
- **17.5** Beacon generation and timing
- **17.6** Adding station state, keys, A-MPDU, and channel contexts
- **17.7** Adding MLO: link-aware callbacks
- **17.8** Error handling, removal, and suspend; common lifetime bugs
- **17.9** Debugfs, tracepoints, and coredumps
- **17.10** Kernel-doc, sparse, smatch, checkpatch.pl, lockdep, KASAN
- **17.11** Reading `mac80211_hwsim` as a reference driver

Diagrams: D39 toy driver objects (class); D40 toy driver load to first ping (sequence)  
Labs: L15, L16  

### Part V: User space and security

#### Module 18. User-space daemons

*Key question: Which daemon should own the connection, and how is it controlled?*

- **18.1** wpa_supplicant: event loop, driver interface, SME, EAP and RSN state machines
- **18.2** hostapd: shared code, BSS configuration, RADIUS, control interface
- **18.3** iwd: architecture, kernel crypto, integrated network configuration
- **18.4** Control interfaces: Unix socket, D-Bus, event monitoring
- **18.5** Network selection, blocklists, background scan, and roaming decisions
- **18.6** 802.1X frames: packet socket and nl80211 control port
- **18.7** Integration: NetworkManager, systemd-networkd, ConnMan, OpenWrt netifd
- **18.8** Build-time configuration for embedded targets: size, TLS library, disabled features
- **18.9** Wi-Fi provisioning: DPP, SoftAP, Bluetooth LE; WPS and why to disable it
- **18.10** wpa_supplicant or iwd: selection criteria

Diagrams: D41 wpa_supplicant internals (component); D42 daemon control interfaces (component); D43 roaming decision and execution (sequence)  
Lab: L17  

#### Module 19. Wi-Fi security protocols

*Key question: What does each mechanism protect, and what does it leave exposed?*

- **19.1** Threat model: passive listener, active on-path attacker, rogue AP, malicious client
- **19.2** RSN concepts: AKM, cipher suites, RSN element, PMK, PTK, GTK, IGTK, BIGTK
- **19.3** 4-way handshake and group handshake: messages, nonces, replay counters, MIC
- **19.4** WPA2-Personal and offline dictionary attacks
- **19.5** WPA3-Personal: SAE commit and confirm, hash-to-element, anti-clogging, password identifiers
- **19.6** Transition mode, downgrade risk, transition disable, and RSN overriding
- **19.7** Enterprise: 802.1X, EAP-TLS, PEAP, TEAP, RADIUS, server certificate validation, 192-bit mode
- **19.8** Enhanced Open (OWE) and its limits against active attackers
- **19.9** Management frame protection, SA Query, and beacon protection
- **19.10** Operating channel validation and protection of A-MSDU headers (SPP)
- **19.11** Fast transition, FILS, PMKSA caching, and opportunistic key caching
- **19.12** Ciphers: CCMP-128/256, GCMP-128/256, legacy TKIP and WEP
- **19.13** Where each key lives: daemon, kernel, firmware, hardware
- **19.14** Requirements specific to 6 GHz and Wi-Fi 7
- **19.15** IEEE 802.11bi privacy features: association frame encryption, PMKID privacy, and support added in hostap 2.12

Diagrams: D44 RSN key hierarchy (object); D45 SAE exchange (sequence); D46 4-way handshake with kernel key installation (sequence); D47 EAP-TLS through RADIUS (sequence)  
Illustrations: I12 protection coverage by frame type  
Lab: L18  

#### Module 20. Attack surface and hardening

*Key question: What can an attacker in radio range reach before authentication?*

- **20.1** Trust boundaries: air, firmware, bus, kernel, daemon, management plane
- **20.2** Pre-authentication parsers in the kernel, daemons, and firmware
- **20.3** Case study, protocol: KRACK, Dragonblood, FragAttacks, SSID Confusion
- **20.4** Case study, queues and client isolation: MacStealer and Framing Frames
- **20.5** Case study, kernel parser: the October 2022 mac80211 beacon and element bugs
- **20.6** Case study, daemon: CVE-2026-58374, MLO association parsing in hostapd before 2.12
- **20.7** Case study, authentication logic: CVE-2023-52160 (wpa_supplicant) and CVE-2023-52161 (iwd)
- **20.8** Firmware threats: DMA access, IOMMU, signed firmware, opaque updates
- **20.9** Denial of service: deauthentication, association flooding, channel switch abuse, jamming
- **20.10** Rogue AP detection and wireless intrusion detection with monitor mode
- **20.11** Hardening the kernel: unused drivers and modes, build options, IOMMU, module signing
- **20.12** Hardening daemons: least privilege, systemd sandboxing, seccomp, SELinux or AppArmor, reduced build
- **20.13** Hardening configuration: PMF required, WPA3 only, certificate pinning, isolated VLANs
- **20.14** Credential storage: PSK files, TPM, OP-TEE, PKCS#11
- **20.15** Vulnerability management: SBOM for driver, firmware, and daemons; backport tracking

Diagrams: D48 trust boundaries and data flow (data flow); D49 attack tree for a connected device (tree)  
Lab: L19  

### Part VI: Engineering and production

#### Module 21. Debugging and observability

*Key question: Which evidence separates a radio, driver, protocol, or configuration problem?*

- **21.1** Method: symptom, layer, evidence, hypothesis, test
- **21.2** Quick state: iw dev, iw link, iw station dump, iw survey dump, rfkill
- **21.3** Events: iw event -t, wpa_cli, iwmon, nlmon
- **21.4** Kernel logs and dynamic debug; decoding reason and status codes
- **21.5** debugfs tour: phy, interface, station, queues, keys
- **21.6** Tracing: trace-cmd with cfg80211, mac80211, and driver events
- **21.7** bpftrace and BTF: latency, drops, state transitions
- **21.8** Over-the-air capture: placement, channel width, radiotap, OFDMA and MLO blind spots
- **21.9** Correlating capture, kernel, and daemon timestamps
- **21.10** Firmware logs and coredumps
- **21.11** Playbooks: cannot see the AP, cannot associate, 4-way handshake timeout, random disconnection, roaming loop, no traffic while associated
- **21.12** Fleet telemetry: useful metrics, privacy, and data volume

Diagrams: D50 diagnostic decision tree (activity); D51 observation points in the stack (component)  
Lab: L20  

#### Module 22. Performance engineering

*Key question: Where is the bottleneck: air, bus, CPU, or queue?*

- **22.1** Test method: conducted or over the air, baseline, repeatability, confidence intervals
- **22.2** Metrics: throughput, latency under load, airtime, retry rate, CPU per gigabit
- **22.3** Tools: iperf3, Flent, perf, survey data
- **22.4** CPU cost: interrupt affinity, threaded NAPI, GRO, encapsulation offload, crypto offload
- **22.5** Bus limits: SDIO clock and width, USB, PCIe link state
- **22.6** Routing and bridging on small SoCs: flowtables and hardware offload
- **22.7** Low latency: queue limits, aggregation limits, power-save trade-offs
- **22.8** TCP over Wi-Fi: ACK compression and pacing

Diagrams: D52 bottleneck isolation (activity)  
Illustrations: I13 latency under load, annotated example  
Lab: L21  

#### Module 23. Embedded integration and compliance

*Key question: What does it take to ship Wi-Fi and maintain it?*

- **23.1** Board bring-up order: power, clock, reset, enumeration, firmware, scan, association
- **23.2** Power sequencing: mmc-pwrseq, the power sequencing subsystem, regulators, 32 kHz clock, enable pins
- **23.3** Device tree: SDIO, PCIe, and SoC-integrated radios; out-of-band interrupts; wake-up sources
- **23.4** MAC address and calibration data from NVMEM; frequency limits
- **23.5** Kernel configuration: minimal options, module or built-in, firmware availability at probe
- **23.6** Yocto and Buildroot: firmware packages, licenses, wireless-regdb, daemon configuration
- **23.7** Boot time: asynchronous probe, firmware loading, fast reconnection
- **23.8** Factory test: calibration, test firmware, RF test modes, locking them before shipment
- **23.9** Robust updates: matching kernel, firmware, and board data; rollback
- **23.10** EU: Radio Equipment Directive, cybersecurity requirements and EN 18031, Cyber Resilience Act
- **23.11** US: FCC modular approval and software control of radio parameters
- **23.12** Long-term maintenance: backports, driver end of life, firmware support contracts

Diagrams: D53 SDIO module power-up (sequence); D54 build and update chain for driver, firmware, and calibration (component)  
Illustrations: I14 annotated reference board with an SDIO Wi-Fi module  
Lab: L22  

#### Module 24. Testing, fuzzing, CI, and upstreaming

*Key question: How can a Wi-Fi regression be caught before the field does?*

- **24.1** Test pyramid: KUnit, hwsim, hardware in the loop, field
- **24.2** The hostap hwsim test suite: structure, VM runner, coverage
- **24.3** KUnit tests in cfg80211, mac80211, and drivers
- **24.4** Fuzzing: syzkaller with simulated 802.11, daemon fuzzers, sanitizers
- **24.5** GitLab CI pipeline: build, static analysis, VM tests, artifacts, security scan
- **24.6** Hardware farm: attenuators, shielded boxes, reference APs
- **24.7** Preparing a wireless patch: tree, subject prefix, Fixes: tag, cover letter, review
- **24.8** Course synthesis: one frame, every layer

Diagrams: D55 CI pipeline (activity); D56 hwsim test runner (deployment)  
Lab: L23  

### Part VII: Firmware and reverse engineering

This part is additive: it renumbers nothing and ships as the autonomous "Firmware and reverse engineering" track. Module 25 is the companion to Module 16 (the "16A" firmware deep dive). Every module and lab works only on firmware for hardware the engineer owns, for interoperability, maintenance, and security, and never redistributes firmware: the legal basis (EU Directive 2009/24/EC, US DMCA 1201 security-research and interoperability exemptions) and the no-redistribution rule are stated on the first slide of each module and checked by the labs (V24 to V26).

#### Module 25. Wi-Fi firmware internals

*Key question: What does the firmware decide that the host cannot?*

- **25.1** Why the real-time MAC lives in firmware: SIFS, ACK, and Block Ack deadlines in microseconds, and what that means for SoftMAC versus FullMAC
- **25.2** Chip hardware model: RISC cores (ARC, Xtensa, Cortex-M/R), SRAM, DMA, and the shared host/firmware memory window
- **25.3** Firmware file anatomy: TLV containers (iwlwifi .ucode), multi-image formats (ath10k), board-2.bin, calibration and NVMEM, signatures
- **25.4** Boot and the "alive" handshake; the command and event protocol (iwlwifi host commands, ath WMI, mt76 MCU)
- **25.5** The TX and RX paths across the host/firmware boundary
- **25.6** Firmware crash, devcoredump, and recovery; what the host can and cannot do about it
- **25.7** Offload boundaries revisited: what moves into firmware and the attack surface it creates

Diagrams: D57 chip hardware model (component); D58 boot and alive handshake (sequence); D59 host command and event protocol (sequence); D60 firmware crash and devcoredump recovery (state)  
Illustrations: I15 annotated firmware TLV container; I16 shared host/firmware memory window  
Labs: L24, L25  

#### Module 26. Firmware reverse engineering: the interface

*Key question: How is the host/firmware protocol recovered, from the outside in?*

- **26.1** Legal and ethical frame: own hardware, interoperability and security, no redistribution, coordinated disclosure
- **26.2** Recover the protocol from open sources first: in-tree driver headers, command and event enums, structure layouts
- **26.3** Live capture: usbmon for USB devices, ftrace and tracepoints for the driver, drgn on the DMA rings
- **26.4** Differential field analysis: vary one input, diff the frames, label the fields
- **26.5** Write a dissector: a Wireshark Lua or scapy layer for the recovered protocol
- **26.6** Parse the firmware containers with binwalk and a custom TLV reader
- **26.7** From interface to image: locate the handlers that the protocol reaches

Diagrams: D61 protocol recovery workflow (activity); D62 capture path: usbmon, ftrace, drgn (component); D63 differential field analysis (activity)  
Illustrations: I17 command and event field map  
Labs: L26, L27  

#### Module 27. Firmware reverse engineering: static and dynamic

*Key question: How is a firmware handler understood and audited safely?*

- **27.1** Identify the architecture and endianness; find the load address and the reset vector
- **27.2** Load the image in Ghidra; SLEIGH for exotic cores; recover memory regions
- **27.3** Recover the command dispatch table and name the handlers
- **27.4** Emulate one handler under Unicorn or QEMU, with a minimal harness
- **27.5** Audit a parser reachable over the air: bounds, lengths, and element handling
- **27.6** From a finding to a fix: coordinated disclosure and a backport
- **27.7** Synthesis: one malformed element, from the air to the vulnerable handler

Diagrams: D64 architecture identification (activity); D65 Ghidra loading and SLEIGH (component); D66 dispatch table recovery (class); D67 handler emulation under Unicorn (sequence); D68 coordinated disclosure timeline (activity)  
Illustrations: I18 firmware image memory map; I19 dispatch table and call graph; I20 emulation harness  
Labs: L28, L29  

## 6. Labs

Core labs run in a virtual machine with `mac80211_hwsim`. HW marks labs that need physical hardware for the full result; each has a simulated or recorded-data fallback.

| Lab | Module | Title | Minutes | Needs | Verifiable result |
|---|---|---|---|---|---|
| L01 | 1 | Map the stack on a running system | 20 | VM | Table of phy, driver, bus, firmware, and daemon |
| L02 | 2 | Compute PHY rates and airtime | 15 | Python | Script matches the published rate tables on given cases |
| L03 | 3 | Dissect a full association capture | 30 | Capture file | Each frame labeled with its role and sender |
| L04 | 4 | Build the simulated testbed | 30 | VM | Two namespaces ping each other over WPA2, with a capture |
| L05 | 5 | Walk live kernel objects with drgn | 30 | VM | Printed tree from wiphy to stations |
| L06 | 6 | Write an nl80211 client | 45 | VM | Client triggers a scan and prints the BSS list |
| L07 | 7 | Trace an association | 40 | VM | Annotated timeline from request to authorized port |
| L08 | 8 | Follow a packet through transmit | 35 | VM | Function trace showing the normal path and the fast path |
| L09 | 9 | Explain dropped frames | 25 | VM | Drop reason identified for each injected fault |
| L10 | 10 | Observe queues and airtime fairness | 25 | HW | Latency compared with two airtime settings |
| L11 | 12 | Set up an MLO connection | 35 | VM | Two links active, per-link statistics displayed |
| L12 | 13 | Measure power save and wake-up | 20 | HW | Wake-up reason and DTIM effect documented |
| L13 | 14 | Regulatory changes and simulated radar | 35 | VM | AP leaves the channel after a simulated radar event |
| L14 | 15 | Build a three-node mesh | 25 | VM | Path changes after a node is removed |
| L15 | 17 | Write a minimal cfg80211 driver | 45 | VM | iw scans and connects to a fake BSS |
| L16 | 17 | Write a minimal mac80211 driver | 45 | VM | Two toy radios associate and exchange a ping |
| L17 | 18 | Control the daemons by program | 30 | VM | Script reacts to disconnection and roam events |
| L18 | 19 | Deploy WPA3-SAE and EAP-TLS | 35 | VM | Both networks work; an invalid server certificate is rejected |
| L19 | 20 | Audit and harden an access point | 40 | VM | Before-and-after report, with a sandboxed hostapd |
| L20 | 21 | Diagnose six injected faults | 50 | VM | Root cause and supporting evidence for each fault |
| L21 | 22 | Locate a throughput bottleneck | 40 | HW | Limiting layer identified with measurements |
| L22 | 23 | Integrate an SDIO module | 35 | HW | Device tree fragment, image recipe, and boot log checklist |
| L23 | 24 | Run Wi-Fi tests in CI | 30 | VM | Pipeline fails on a seeded regression and passes once fixed |
| L24 | 25 | Dissect firmware container files | 30 | VM | TLV and multi-image layout parsed, sections and signature located |
| L25 | 25 | Parse a devcoredump and trace the command ring | 30 | VM | Last commands before a crash recovered from a sample dump |
| L26 | 26 | Recover a protocol and write a dissector | 45 | VM | Dissector labels command and event frames of a sample capture |
| L27 | 26 | Capture a live firmware interface | 30 | HW | usbmon or ftrace capture decoded; sample-capture fallback |
| L28 | 27 | Identify the architecture and map an image | 45 | VM | Architecture, load address, and sections of a sample blob found |
| L29 | 27 | Emulate a handler and audit a parser | 45 | VM | A handler runs under emulation; an injected bug is located |
|  |  | Total | 985 |  |  |

Each lab folder contains README.md (instructions), `start/`, `solution/`, `check.sh` (automatic result check), and `trainer.md`.

Safety rule: labs that send disruptive or malformed frames run only on `mac80211_hwsim` or inside a shielded setup owned by the trainer.

## 7. Diagrams and illustrations

### Inventory

| Kind | Count |
|---|---|
| Class and object | 8 |
| Sequence | 25 |
| State | 7 |
| Activity and decision | 12 |
| Component | 12 |
| Deployment | 2 |
| Data flow and tree | 2 |
| Total diagrams | 68 |
| Total illustrations | 20 |

### Standards

- Sources: Mermaid (`.mmd`) by default; Graphviz (`.dot`) when layout control is needed; hand-written SVG for illustrations.
- File names: `D18-transmit-path.mmd`, `I05-frame-format.svg`.
- Notation: UML semantics. Object diagrams use real structure names and show ownership, multiplicity, and protecting lock.
- Sequence diagrams: one lifeline per process, kernel layer, firmware, or peer. Boundary crossings are labeled with the real command, callback, or frame.
- Color code: user space, kernel, driver, firmware, and air each keep one color throughout. Color never carries meaning alone.
- Legibility: at most 12 nodes on a slide; larger diagrams are split into overview and detail.
- Traceability: each diagram records the kernel version and source files it was checked against.
- Origin: all illustrations are original work.

## 8. Repository layout

```text
.
├── README.md                  # This plan and entry point
├── Makefile                   # course-*, handbook, examples, and lab targets
├── .gitignore                 # Excludes book/other/ and build output
├── book/other/                # Local reference documents, never committed
├── presentation/              # 00-introduction.md to 24-testing-upstreaming.md
├── appendices/                # A-glossary.md to N-review-questions.md
├── diagrams/                  # D01 to D56: .mmd and .dot sources
├── illustrations/             # I01 to I14: hand-written .svg
├── labs/
│   ├── versions.lock          # Pinned kernel, hostap, and wmediumd versions
│   ├── common/                # Dockerfile, kernel fragment, VM runner, helpers
│   └── L01-*/ ... L23-*/      # README, start/, solution/, check.sh, trainer.md
├── trainer/                   # Timing, tracks, and authoring guide
├── tools/
│   ├── md2pdf.py              # Markdown to PDF converter
│   ├── check_plan.py          # Compares the course with this plan
│   ├── docker-pdf.sh          # Runs md2pdf.py in its image, without network
│   ├── sync_readme.py         # Syncs this plan's counts to the module files
│   ├── firmware-re/           # Firmware analysis toolkit for Modules 25-27
│   ├── Dockerfile             # PDF tool image
│   ├── requirements.txt
│   ├── themes/                # Slide and handbook style sheets
│   └── tests/                 # Unit tests of the converter
├── dist/                      # Generated PDFs, committed
├── docs/                      # Reference handbook (sources, PDF, build script)
├── examples/                  # Example programs and scripts of the handbook
├── lab/                       # Lab image of the handbook
├── results/                   # Real output of the handbook's lab
└── build/                     # Work directory, not committed
```

## 9. PDF converter specification

`tools/md2pdf.py` converts the Markdown sources to PDF. It targets Python 3.11 or later.

### Pipeline

1. Read `presentation/*.md` in numeric order and validate the front matter.
1. Render Mermaid and Graphviz sources, using a cache keyed by content hash.
1. Convert Markdown to HTML with Pandoc, including syntax highlighting.
1. Apply the selected theme and produce the PDF with WeasyPrint.
1. Check the result: missing images, broken internal links, overflowing slides.

Mermaid output is embedded as high-resolution PNG, because WeasyPrint does not render the `foreignObject` labels found in Mermaid SVG files. Hand-written SVG illustrations stay vector.

### Command line

| Option | Effect |
|---|---|
| `--format slides` | 16:9 slides, one per level-2 heading |
| `--format handbook` | A4 or Letter document with speaker notes as body text |
| `--modules 1,5-9` | Build selected modules |
| `--track kernel` | Build a predefined track |
| `--paper a4` or `--paper letter` | Handbook page size |
| `--output FILE` | Output path; default is under build/ |
| `--check` | Validate sources without building a PDF |
| `--no-cache` | Render every diagram again |

### Requirements

- No shell interpolation: external tools run with argument lists.
- No network access during a build; fonts and themes are local.
- Clear nonzero exit code and message when a tool or an image is missing.
- Reproducible output with `SOURCE_DATE_EPOCH`.
- PDF bookmarks, table of contents, page numbers, document metadata.
- Unit tests for argument parsing, ordering, caching, and link checks.

## 10. Writing rules

- Language: US technical English, active voice, short sentences.
- Slides: one idea per slide, with a title that states it; details go into speaker notes.
- Module template: key question, objectives, content, source walk, lab, common mistakes, summary, review questions.
- Terms: use the standard's term first, then the kernel name in code font. Define each acronym once per module.
- Code: every excerpt names its file and kernel version. Excerpts stay under 25 lines.
- Commands: tested in the lab image, with real output shortened only where marked.
- Claims: version-dependent claims cite a commit, kernel document, release note, or standard clause.
- Stability labels: mark interfaces as stable UAPI, in-kernel API, or debug only.
- Callouts: "On older kernels," "Security," "Embedded," and "Pitfall."
- IEEE text: paraphrase and cite the clause; do not copy text or figures from the standard.

## 11. Verification register

These points must be checked against primary sources before the related module is written.

| ID | Point to verify | Modules | Source |
|---|---|---|---|
| V01 | Official 2026 LTS version | All | kernel.org releases page |
| V02 | Exact release of each MLO building block, 6.1 to 7.4 | 5, 7, 12 | Git history |
| V03 | Release in which each mac80211 mutex was replaced by the wiphy mutex | 5 | Git history |
| V04 | Release that made the pull-mode transmit path universal | 8 | Git history |
| V05 | Current Wireless Extensions behavior, especially with Wi-Fi 7 devices | 1 | net/wireless/, Kconfig |
| V06 | nl80211 YAML specification: first release and coverage | 6 | Documentation/netlink/specs/ |
| V07 | State of UHR support in 7.4, by layer and driver | 12 | wireless-next pull requests |
| V08 | 802.11bn draft number and expected approval date | 12 | IEEE 802.11 working group |
| V09 | MLO support by driver, for station and AP | 12, 16 | Driver source and release notes |
| V10 | MLO modes that `mac80211_hwsim` can simulate | 12, L11 | hwsim source, hostap tests |
| V11 | NAN kernel API status in 7.4 | 15 | nl80211.h, pull requests |
| V12 | AQL behavior for multicast, added in the August 2026 cycle | 10 | net/mac80211/ |
| V13 | CVE identifiers, affected versions, and fixes for each case study | 20 | Upstream advisories, kernel CVE list |
| V14 | Recent research on client isolation bypass | 20 | Original papers |
| V15 | 6 GHz and VLP rules in the EU, France, and the US | 14 | ARCEP, ETSI, FCC |
| V16 | EN 18031 status and Cyber Resilience Act dates | 23 | Official Journal of the EU |
| V17 | WPA3 requirements for 6 GHz and Wi-Fi 7 | 19 | Wi-Fi Alliance specifications |
| V18 | Power sequencing bindings for common Wi-Fi modules | 23 | Documentation/devicetree/bindings/ |
| V19 | EAP-TEAP compatibility break in hostap 2.12 (RFC 9930) | 19 | hostap ChangeLog |
| V24 | Firmware file and protocol facts: TLV container, alive handshake, command enums | 25 | In-tree driver headers and sources |
| V25 | Each reverse-engineering step is confined to owned hardware; no firmware is redistributed | 26, 27 | Lab design review |
| V26 | Legal basis cited correctly: EU Directive 2009/24/EC, US DMCA 1201 exemptions | 26, 27 | Primary legal texts |

## 12. Production roadmap

| Step | Deliverable | Exit criterion |
|---|---|---|
| 1 | Plan review | Duration, kernel floor, and hardware agreed |
| 2 | `md2pdf.py`, theme, and one sample module | Slides and handbook build from a clean checkout |
| 3 | Lab image and L04 | `check.sh` passes on two different hosts |
| 4 | Pilot: Module 8 with L08 | Timed dry run; template adjusted |
| 5 | Parts I and II | Verification items for these modules closed |
| 6 | Parts III and IV | Both toy drivers build on the oldest and newest kernels |
| 7 | Part V | Security review of labs and case studies |
| 8 | Part VI and appendices | CI runs every VM lab |
| 9 | Full dry run | Timing within 10% of the course map |
| 10 | Release 1.0 | Tagged sources, PDFs, and release notes |

Module 8 is the pilot because it combines dense source code, activity and sequence diagrams, and a tracing lab.

## 13. Appendices

| ID | Title | Content |
|---|---|---|
| A | Glossary | 802.11 and kernel terms, with cross-references |
| B | Kernel compatibility matrix | Features and APIs, 6.1 to 7.4 |
| C | iw and daemon cheat sheet | Commands by task |
| D | nl80211 reference | Main commands, attributes, and events |
| E | cfg80211_ops and ieee80211_ops reference | Callback, context, locks, mandatory or optional |
| F | Reason and status codes | Meaning, usual cause, first check |
| G | Tracepoints and debugfs | Entry, content, stability |
| H | bpftrace and drgn scripts | Commented scripts used in the labs |
| I | Kernel configuration | Minimal, debug, and production fragments |
| J | Driver and chip matrix | Bus, architecture, modes, firmware, upstream state |
| K | Device tree examples | SDIO, PCIe, and SoC-integrated radios |
| L | Hardening checklist | Kernel, daemon, configuration, firmware |
| M | Bring-up checklist | From power rails to certification |
| N | Review questions and answers | At least five per module |

## 14. References

### Kernel

- [Linux 802.11 Driver Developer's Guide](https://docs.kernel.org/driver-api/80211/index.html)
- [Linux Wireless documentation](https://wireless.docs.kernel.org/)
- [linux-wireless mailing list archive](https://lore.kernel.org/linux-wireless/)
- [wireless-next tree](https://git.kernel.org/pub/scm/linux/kernel/git/wireless/wireless-next.git/)

### User space

- [hostapd and wpa_supplicant](https://w1.fi/)
- [hostap releases](https://w1.fi/releases/) and [security advisories](https://w1.fi/security/)
- [iwd](https://iwd.wiki.kernel.org/)
- [wireless-regdb](https://git.kernel.org/pub/scm/linux/kernel/git/wens/wireless-regdb.git/)

### Security research

- [KRACK](https://www.krackattacks.com/)
- [Dragonblood](https://wpa3.mathyvanhoef.com/)
- [FragAttacks](https://www.fragattacks.com/)

### Standards

IEEE Std 802.11-2024; IEEE Std 802.11be-2024; Wi-Fi Alliance WPA3 Specification; RFC 5216 and RFC 9190 (EAP-TLS); RFC 8110 (OWE); RFC 7664 (Dragonfly).

### Books

Documents placed in `book/other/` are used as local background reading. They are not committed or copied into the course.

# Reference handbook

The handbook came first and stands on its own. The course links to it for background.

A technical reference for Linux engineers, December 2026 edition (Linux 7.3,
wpa_supplicant/hostapd 2.11 upstream — 2.10 in the reproducible Debian-trixie
lab, iwd 3.x). A companion to the Bluetooth edition in
the same style: every layer from the radio to the application, built around the
real Linux stack — **cfg80211 / mac80211 / nl80211**, the drivers,
`wpa_supplicant` / `iwd` / `hostapd` and NetworkManager — with diagrams,
sequence diagrams, command lines and compilable code in C, C++23, Rust, Go,
Node.js and Python 3.

Covered: the 802.11 standards and generations (Wi-Fi 1–8), the radio (2.4/5/6
GHz, channels, DFS, regulation), the PHY (OFDM/OFDMA, MIMO, MCS, PPDU formats),
the MAC (frame types, addressing, CSMA/CA, EDCA, aggregation), topologies,
connecting (scan/auth/assoc/roaming), management frames and information
elements, **security from WEP to WPA3/SAE/OWE and the 4-way handshake**, the
Linux wireless stack and **drivers in depth + hardening**, user space, a full
**command-line tool reference with refcards**, monitor mode / radiotap /
injection, **Wi-Fi attacks and intrusion detection**, capture/injection
tooling, debugging, programming, and kernel development.

### Handbook contents

Links open the matching section of [`docs/wifi-stack-linux.md`](docs/wifi-stack-linux.md); the same book is
available as a [PDF](docs/wifi-stack-linux.pdf).

- [About This Edition](docs/wifi-stack-linux.md#about-this-edition)
- [1. A Short History of Wi-Fi](docs/wifi-stack-linux.md#1-a-short-history-of-wi-fi)
- [2. Standards, Generations and the Wi-Fi Alliance](docs/wifi-stack-linux.md#2-standards-generations-and-the-wi-fi-alliance)
- [3. The Radio: Bands, Channels and Regulation](docs/wifi-stack-linux.md#3-the-radio-bands-channels-and-regulation)
- [4. The PHY Layer](docs/wifi-stack-linux.md#4-the-phy-layer)
- [5. The 802.11 MAC](docs/wifi-stack-linux.md#5-the-80211-mac)
- [6. Topologies and Operating Modes](docs/wifi-stack-linux.md#6-topologies-and-operating-modes)
- [7. Connecting: Scanning, Authentication, Association](docs/wifi-stack-linux.md#7-connecting-scanning-authentication-association)
- [8. 802.11 Frame Formats and Information Elements](docs/wifi-stack-linux.md#8-80211-frame-formats-and-information-elements)
- [9. Security: WEP to WPA3](docs/wifi-stack-linux.md#9-security-wep-to-wpa3)
- [10. The Linux Wireless Stack](docs/wifi-stack-linux.md#10-the-linux-wireless-stack)
- [11. Drivers in Depth](docs/wifi-stack-linux.md#11-drivers-in-depth)
- [12. Driver and Stack Hardening](docs/wifi-stack-linux.md#12-driver-and-stack-hardening)
- [13. User Space: Supplicant, hostapd, NetworkManager, iwd](docs/wifi-stack-linux.md#13-user-space-supplicant-hostapd-networkmanager-iwd)
- [14. Installation and Configuration](docs/wifi-stack-linux.md#14-installation-and-configuration)
- [15. Tool Reference](docs/wifi-stack-linux.md#15-tool-reference)
- [16. Everyday Tasks](docs/wifi-stack-linux.md#16-everyday-tasks)
- [17. Monitor Mode, Radiotap and Packet Injection](docs/wifi-stack-linux.md#17-monitor-mode-radiotap-and-packet-injection)
- [18. Wi-Fi Attacks and Intrusion Detection](docs/wifi-stack-linux.md#18-wi-fi-attacks-and-intrusion-detection)
- [19. Capture and Injection Tooling](docs/wifi-stack-linux.md#19-capture-and-injection-tooling)
- [20. Debugging and Testing](docs/wifi-stack-linux.md#20-debugging-and-testing)
- [21. Programming](docs/wifi-stack-linux.md#21-programming)
- [22. Kernel Development](docs/wifi-stack-linux.md#22-kernel-development)
- [23. Links and Standards](docs/wifi-stack-linux.md#23-links-and-standards)
- [Annex A. Glossary](docs/wifi-stack-linux.md#annex-a-glossary)
- [Annex B. Command-Line Refcards](docs/wifi-stack-linux.md#annex-b-command-line-refcards)
- [Annex C. 802.11 Frame Types and Subtypes](docs/wifi-stack-linux.md#annex-c-80211-frame-types-and-subtypes)
- [Annex D. Channel and Frequency Quick Reference](docs/wifi-stack-linux.md#annex-d-channel-and-frequency-quick-reference)
- [Annex E. nl80211 Command Cheat Sheet (for the C/Go/Rust examples)](docs/wifi-stack-linux.md#annex-e-nl80211-command-cheat-sheet-for-the-cgorust-examples)

<details>
<summary><b>Detailed contents, with every section</b> (⚠ = authorized testing only)</summary>

- [About This Edition](docs/wifi-stack-linux.md#about-this-edition)
- [1. A Short History of Wi-Fi](docs/wifi-stack-linux.md#1-a-short-history-of-wi-fi)
- [2. Standards, Generations and the Wi-Fi Alliance](docs/wifi-stack-linux.md#2-standards-generations-and-the-wi-fi-alliance)
  - [2.1 The amendment-to-generation map](docs/wifi-stack-linux.md#21-the-amendment-to-generation-map)
  - [2.2 The supporting amendments](docs/wifi-stack-linux.md#22-the-supporting-amendments)
- [3. The Radio: Bands, Channels and Regulation](docs/wifi-stack-linux.md#3-the-radio-bands-channels-and-regulation)
  - [3.1 The three bands](docs/wifi-stack-linux.md#31-the-three-bands)
  - [3.2 Channel width and bonding](docs/wifi-stack-linux.md#32-channel-width-and-bonding)
  - [3.3 DFS and radar coexistence](docs/wifi-stack-linux.md#33-dfs-and-radar-coexistence)
  - [3.4 Regulatory domains on Linux](docs/wifi-stack-linux.md#34-regulatory-domains-on-linux)
- [4. The PHY Layer](docs/wifi-stack-linux.md#4-the-phy-layer)
  - [4.1 From DSSS to OFDM to OFDMA](docs/wifi-stack-linux.md#41-from-dsss-to-ofdm-to-ofdma)
  - [4.2 Modulation and coding (MCS)](docs/wifi-stack-linux.md#42-modulation-and-coding-mcs)
  - [4.3 MIMO and spatial streams](docs/wifi-stack-linux.md#43-mimo-and-spatial-streams)
  - [4.4 The PPDU: preamble formats](docs/wifi-stack-linux.md#44-the-ppdu-preamble-formats)
- [5. The 802.11 MAC](docs/wifi-stack-linux.md#5-the-80211-mac)
  - [5.1 Three frame classes](docs/wifi-stack-linux.md#51-three-frame-classes)
  - [5.2 The MAC frame format](docs/wifi-stack-linux.md#52-the-mac-frame-format)
  - [5.3 Medium access: CSMA/CA, DCF and EDCA](docs/wifi-stack-linux.md#53-medium-access-csmaca-dcf-and-edca)
  - [5.4 Efficiency: aggregation and block ack](docs/wifi-stack-linux.md#54-efficiency-aggregation-and-block-ack)
- [6. Topologies and Operating Modes](docs/wifi-stack-linux.md#6-topologies-and-operating-modes)
  - [6.1 The operating-mode catalogue](docs/wifi-stack-linux.md#61-the-operating-mode-catalogue)
  - [6.2 Infrastructure BSS: station and access point](docs/wifi-stack-linux.md#62-infrastructure-bss-station-and-access-point)
  - [6.3 Ad-hoc / IBSS](docs/wifi-stack-linux.md#63-ad-hoc--ibss)
  - [6.4 Wi-Fi Direct (P2P)](docs/wifi-stack-linux.md#64-wi-fi-direct-p2p)
  - [6.5 Mesh (802.11s)](docs/wifi-stack-linux.md#65-mesh-80211s)
  - [6.6 Monitor](docs/wifi-stack-linux.md#66-monitor)
  - [6.7 WDS / 4-address / repeater and bridging](docs/wifi-stack-linux.md#67-wds--4-address--repeater-and-bridging)
  - [6.8 TDLS](docs/wifi-stack-linux.md#68-tdls)
  - [6.9 OCB (802.11p / V2X)](docs/wifi-stack-linux.md#69-ocb-80211p--v2x)
  - [6.10 NAN / Wi-Fi Aware](docs/wifi-stack-linux.md#610-nan--wi-fi-aware)
  - [6.11 Multiple VIFs and interface combinations](docs/wifi-stack-linux.md#611-multiple-vifs-and-interface-combinations)
  - [6.12 Choosing a mode: a decision guide](docs/wifi-stack-linux.md#612-choosing-a-mode-a-decision-guide)
- [7. Connecting: Scanning, Authentication, Association](docs/wifi-stack-linux.md#7-connecting-scanning-authentication-association)
  - [7.1 Roaming (802.11k/v/r)](docs/wifi-stack-linux.md#71-roaming-80211kvr)
- [8. 802.11 Frame Formats and Information Elements](docs/wifi-stack-linux.md#8-80211-frame-formats-and-information-elements)
  - [8.1 The general MAC frame](docs/wifi-stack-linux.md#81-the-general-mac-frame)
  - [8.2 Management frames (type 0)](docs/wifi-stack-linux.md#82-management-frames-type-0)
  - [8.3 Control frames (type 1)](docs/wifi-stack-linux.md#83-control-frames-type-1)
  - [8.4 Data frames (type 2)](docs/wifi-stack-linux.md#84-data-frames-type-2)
  - [8.5 Information Elements](docs/wifi-stack-linux.md#85-information-elements)
  - [8.6 EAPOL and the 4-way handshake frames](docs/wifi-stack-linux.md#86-eapol-and-the-4-way-handshake-frames)
  - [8.7 The radiotap header (capture-time metadata)](docs/wifi-stack-linux.md#87-the-radiotap-header-capture-time-metadata)
  - [8.8 Master map: frame/IE → capture → filter → radiotap](docs/wifi-stack-linux.md#88-master-map-frameie--capture--filter--radiotap)
  - [8.9 Real captures from the lab](docs/wifi-stack-linux.md#89-real-captures-from-the-lab)
- [9. Security: WEP to WPA3](docs/wifi-stack-linux.md#9-security-wep-to-wpa3)
  - [9.1 The generations at a glance](docs/wifi-stack-linux.md#91-the-generations-at-a-glance)
  - [9.2 Personal vs Enterprise](docs/wifi-stack-linux.md#92-personal-vs-enterprise)
  - [9.3 WEP, and why it died](docs/wifi-stack-linux.md#93-wep-and-why-it-died)
  - [9.4 WPA2: RSN and CCMP](docs/wifi-stack-linux.md#94-wpa2-rsn-and-ccmp)
  - [9.5 The 4-way handshake](docs/wifi-stack-linux.md#95-the-4-way-handshake)
  - [9.6 WPA3 and PMF](docs/wifi-stack-linux.md#96-wpa3-and-pmf)
  - [9.7 WPS: convenient and dangerous](docs/wifi-stack-linux.md#97-wps-convenient-and-dangerous)
  - [9.8 The ciphers and primitives in detail](docs/wifi-stack-linux.md#98-the-ciphers-and-primitives-in-detail)
  - [9.9 The key hierarchy and KDFs](docs/wifi-stack-linux.md#99-the-key-hierarchy-and-kdfs)
  - [9.10 SAE / Dragonfly (WPA3-Personal)](docs/wifi-stack-linux.md#910-sae--dragonfly-wpa3-personal)
  - [9.11 OWE / Enhanced Open](docs/wifi-stack-linux.md#911-owe--enhanced-open)
  - [9.12 802.1X / EAP cryptography](docs/wifi-stack-linux.md#912-8021x--eap-cryptography)
  - [9.13 Fast BSS Transition (802.11r) key hierarchy](docs/wifi-stack-linux.md#913-fast-bss-transition-80211r-key-hierarchy)
  - [9.14 The Linux implementation: where the crypto runs](docs/wifi-stack-linux.md#914-the-linux-implementation-where-the-crypto-runs)
  - [9.15 Seeing the negotiated crypto (lab)](docs/wifi-stack-linux.md#915-seeing-the-negotiated-crypto-lab)
  - [9.16 Hardening: what to require in 2026](docs/wifi-stack-linux.md#916-hardening-what-to-require-in-2026)
- [10. The Linux Wireless Stack](docs/wifi-stack-linux.md#10-the-linux-wireless-stack)
  - [10.1 The layered architecture](docs/wifi-stack-linux.md#101-the-layered-architecture)
  - [10.2 SoftMAC vs FullMAC: the driver split](docs/wifi-stack-linux.md#102-softmac-vs-fullmac-the-driver-split)
  - [10.3 The data path: TX, RX and the 802.11↔802.3 conversion](docs/wifi-stack-linux.md#103-the-data-path-tx-rx-and-the-802118023-conversion)
  - [10.4 Interface types (the virtual-interface model)](docs/wifi-stack-linux.md#104-interface-types-the-virtual-interface-model)
  - [10.5 cfg80211: the configuration and regulatory core](docs/wifi-stack-linux.md#105-cfg80211-the-configuration-and-regulatory-core)
  - [10.6 mac80211: the soft-MAC engine](docs/wifi-stack-linux.md#106-mac80211-the-soft-mac-engine)
  - [10.7 nl80211: the netlink control plane](docs/wifi-stack-linux.md#107-nl80211-the-netlink-control-plane)
  - [10.8 User-space components attached to the stack](docs/wifi-stack-linux.md#108-user-space-components-attached-to-the-stack)
  - [10.9 Wi-Fi Direct, mesh, and the authentication offload boundary](docs/wifi-stack-linux.md#109-wi-fi-direct-mesh-and-the-authentication-offload-boundary)
  - [10.10 Regulatory data and firmware on disk](docs/wifi-stack-linux.md#1010-regulatory-data-and-firmware-on-disk)
  - [10.11 The device model: sysfs, debugfs, udev, systemd, initramfs](docs/wifi-stack-linux.md#1011-the-device-model-sysfs-debugfs-udev-systemd-initramfs)
  - [10.12 Alternative and legacy stacks](docs/wifi-stack-linux.md#1012-alternative-and-legacy-stacks)
  - [10.13 Tracing and observability](docs/wifi-stack-linux.md#1013-tracing-and-observability)
  - [10.14 Component → source → package → talks to](docs/wifi-stack-linux.md#1014-component--source--package--talks-to)
  - [10.15 A timeline of the Linux wireless stack](docs/wifi-stack-linux.md#1015-a-timeline-of-the-linux-wireless-stack)
- [11. Drivers in Depth](docs/wifi-stack-linux.md#11-drivers-in-depth)
  - [11.1 Two driver contracts: SoftMAC and FullMAC](docs/wifi-stack-linux.md#111-two-driver-contracts-softmac-and-fullmac)
  - [11.2 The one driver you can run: `mac80211_hwsim`](docs/wifi-stack-linux.md#112-the-one-driver-you-can-run-mac80211_hwsim)
  - [11.3 The in-tree driver tree](docs/wifi-stack-linux.md#113-the-in-tree-driver-tree)
  - [11.4 The real driver families](docs/wifi-stack-linux.md#114-the-real-driver-families)
  - [11.5 Buses](docs/wifi-stack-linux.md#115-buses)
  - [11.6 Firmware](docs/wifi-stack-linux.md#116-firmware)
  - [11.7 Writing a SoftMAC driver: the skeleton](docs/wifi-stack-linux.md#117-writing-a-softmac-driver-the-skeleton)
  - [11.8 Monitor and injection support — the flags](docs/wifi-stack-linux.md#118-monitor-and-injection-support--the-flags)
  - [11.9 Inspecting and debugging a driver](docs/wifi-stack-linux.md#119-inspecting-and-debugging-a-driver)
  - [11.10 Submitting driver work upstream](docs/wifi-stack-linux.md#1110-submitting-driver-work-upstream)
  - [11.11 A timeline of the driver subsystem](docs/wifi-stack-linux.md#1111-a-timeline-of-the-driver-subsystem)
  - [11.12 In the lab](docs/wifi-stack-linux.md#1112-in-the-lab)
- [12. Driver and Stack Hardening](docs/wifi-stack-linux.md#12-driver-and-stack-hardening)
  - [12.1 The kernel-exposed Wi-Fi interfaces: a map](docs/wifi-stack-linux.md#121-the-kernel-exposed-wi-fi-interfaces-a-map)
  - [12.2 procfs: the legacy and the survivors](docs/wifi-stack-linux.md#122-procfs-the-legacy-and-the-survivors)
  - [12.3 sysfs: the stable object tree](docs/wifi-stack-linux.md#123-sysfs-the-stable-object-tree)
  - [12.4 debugfs: the mac80211 tree](docs/wifi-stack-linux.md#124-debugfs-the-mac80211-tree)
  - [12.5 The nl80211 surface that replaced the old /proc knobs](docs/wifi-stack-linux.md#125-the-nl80211-surface-that-replaced-the-old-proc-knobs)
  - [12.6 Secure and optimal configuration](docs/wifi-stack-linux.md#126-secure-and-optimal-configuration)
  - [12.7 The hardening checklist and audit](docs/wifi-stack-linux.md#127-the-hardening-checklist-and-audit)
- [13. User Space: Supplicant, hostapd, NetworkManager, iwd](docs/wifi-stack-linux.md#13-user-space-supplicant-hostapd-networkmanager-iwd)
  - [13.1 The user-space components](docs/wifi-stack-linux.md#131-the-user-space-components)
  - [13.2 Where authentication happens: link layer, RSN, backend](docs/wifi-stack-linux.md#132-where-authentication-happens-link-layer-rsn-backend)
  - [13.3 Personal and PSK-family methods](docs/wifi-stack-linux.md#133-personal-and-psk-family-methods)
  - [13.4 Onboarding: WPS and Wi-Fi Easy Connect (DPP)](docs/wifi-stack-linux.md#134-onboarding-wps-and-wi-fi-easy-connect-dpp)
  - [13.5 Enterprise: 802.1X and the EAP architecture](docs/wifi-stack-linux.md#135-enterprise-8021x-and-the-eap-architecture)
  - [13.6 The EAP method zoo](docs/wifi-stack-linux.md#136-the-eap-method-zoo)
  - [13.7 RADIUS and the AAA backend](docs/wifi-stack-linux.md#137-radius-and-the-aaa-backend)
  - [13.8 The identity store, and where Kerberos actually fits](docs/wifi-stack-linux.md#138-the-identity-store-and-where-kerberos-actually-fits)
  - [13.9 MAC authentication, captive portals, and Passpoint](docs/wifi-stack-linux.md#139-mac-authentication-captive-portals-and-passpoint)
  - [13.10 Authentication acceleration: 802.11r and 802.11ai](docs/wifi-stack-linux.md#1310-authentication-acceleration-80211r-and-80211ai)
  - [13.11 Master comparison and decision guide](docs/wifi-stack-linux.md#1311-master-comparison-and-decision-guide)
  - [13.12 In the lab: association and EAP on mac80211_hwsim](docs/wifi-stack-linux.md#1312-in-the-lab-association-and-eap-on-mac80211_hwsim)
  - [13.13 Installation and configuration (see §14)](docs/wifi-stack-linux.md#1313-installation-and-configuration-see-14)
- [14. Installation and Configuration](docs/wifi-stack-linux.md#14-installation-and-configuration)
- [15. Tool Reference](docs/wifi-stack-linux.md#15-tool-reference)
  - [15.1 The landscape: which tool speaks to what](docs/wifi-stack-linux.md#151-the-landscape-which-tool-speaks-to-what)
  - [15.2 `iw` — the nl80211 command-line front end](docs/wifi-stack-linux.md#152-iw--the-nl80211-command-line-front-end)
  - [15.3 `wpa_supplicant`, `wpa_cli`, `wpa_passphrase`](docs/wifi-stack-linux.md#153-wpa_supplicant-wpa_cli-wpa_passphrase)
  - [15.4 `hostapd` and `hostapd_cli`](docs/wifi-stack-linux.md#154-hostapd-and-hostapd_cli)
  - [15.5 `iwd` and `iwctl`](docs/wifi-stack-linux.md#155-iwd-and-iwctl)
  - [15.6 NetworkManager and `nmcli`](docs/wifi-stack-linux.md#156-networkmanager-and-nmcli)
  - [15.7 `rfkill`](docs/wifi-stack-linux.md#157-rfkill)
  - [15.8 Regulatory: `iw reg`, the kernel regdb, `crda`](docs/wifi-stack-linux.md#158-regulatory-iw-reg-the-kernel-regdb-crda)
  - [15.9 Legacy Wireless Extensions (`iwconfig`, `iwlist`, `iwspy`, `iwpriv`)](docs/wifi-stack-linux.md#159-legacy-wireless-extensions-iwconfig-iwlist-iwspy-iwpriv)
  - [15.10 Capture and monitor tools](docs/wifi-stack-linux.md#1510-capture-and-monitor-tools)
  - [15.11 Underneath the tools: nl80211 by hand, sysfs, debugfs, ethtool](docs/wifi-stack-linux.md#1511-underneath-the-tools-nl80211-by-hand-sysfs-debugfs-ethtool)
  - [15.12 Security and WIDS tooling (authorized use only)](docs/wifi-stack-linux.md#1512-security-and-wids-tooling-authorized-use-only)
  - [15.13 Virtual radios: `mac80211_hwsim` and the lab](docs/wifi-stack-linux.md#1513-virtual-radios-mac80211_hwsim-and-the-lab)
- [16. Everyday Tasks](docs/wifi-stack-linux.md#16-everyday-tasks)
- [17. Monitor Mode, Radiotap and Packet Injection](docs/wifi-stack-linux.md#17-monitor-mode-radiotap-and-packet-injection)
  - [17.1 Monitor mode](docs/wifi-stack-linux.md#171-monitor-mode)
  - [17.2 The radiotap header on capture](docs/wifi-stack-linux.md#172-the-radiotap-header-on-capture)
  - [17.3 Packet injection](docs/wifi-stack-linux.md#173-packet-injection)
  - [17.4 Capturing to disk](docs/wifi-stack-linux.md#174-capturing-to-disk)
  - [17.5 Capturing with decryption keys](docs/wifi-stack-linux.md#175-capturing-with-decryption-keys)
  - [17.6 Capturing on the local host without monitor mode](docs/wifi-stack-linux.md#176-capturing-on-the-local-host-without-monitor-mode)
  - [17.7 Advanced capture](docs/wifi-stack-linux.md#177-advanced-capture)
  - [17.8 Real captures from the lab](docs/wifi-stack-linux.md#178-real-captures-from-the-lab)
- [18. Wi-Fi Attacks and Intrusion Detection](docs/wifi-stack-linux.md#18-wi-fi-attacks-and-intrusion-detection)
  - [18.1 A taxonomy of Wi-Fi attacks](docs/wifi-stack-linux.md#181-a-taxonomy-of-wi-fi-attacks)
  - [18.2 Availability attacks: deauth, disassoc and floods](docs/wifi-stack-linux.md#182-availability-attacks-deauth-disassoc-and-floods)
  - [18.3 Handshake capture and offline cracking](docs/wifi-stack-linux.md#183-handshake-capture-and-offline-cracking)
  - [18.4 Rogue AP, evil twin and MITM](docs/wifi-stack-linux.md#184-rogue-ap-evil-twin-and-mitm)
  - [18.5 WPS attacks](docs/wifi-stack-linux.md#185-wps-attacks)
  - [18.6 Enterprise and EAP attacks](docs/wifi-stack-linux.md#186-enterprise-and-eap-attacks)
  - [18.7 Protocol and implementation attacks](docs/wifi-stack-linux.md#187-protocol-and-implementation-attacks)
  - [18.8 Detecting intrusions on Linux (blue team)](docs/wifi-stack-linux.md#188-detecting-intrusions-on-linux-blue-team)
  - [18.9 Master matrix: tool → attack class → CVE → mitigation](docs/wifi-stack-linux.md#189-master-matrix-tool--attack-class--cve--mitigation)
  - [18.10 Authentication-protocol weaknesses and CVEs (by protocol)](docs/wifi-stack-linux.md#1810-authentication-protocol-weaknesses-and-cves-by-protocol)
  - [18.11 A timeline of Wi-Fi attack research](docs/wifi-stack-linux.md#1811-a-timeline-of-wi-fi-attack-research)
- [19. Capture and Injection Tooling](docs/wifi-stack-linux.md#19-capture-and-injection-tooling)
  - [19.1 Recon and scanning](docs/wifi-stack-linux.md#191-recon-and-scanning)
  - [19.2 Capture and decode](docs/wifi-stack-linux.md#192-capture-and-decode)
  - [19.3 Injection and spoofing](docs/wifi-stack-linux.md#193-injection-and-spoofing)
  - [19.4 Handshake / PMKID cracking](docs/wifi-stack-linux.md#194-handshake--pmkid-cracking)
  - [19.5 Deauth, DoS and stress tools](docs/wifi-stack-linux.md#195-deauth-dos-and-stress-tools)
  - [19.6 Rogue-AP, evil-twin and enterprise frameworks](docs/wifi-stack-linux.md#196-rogue-ap-evil-twin-and-enterprise-frameworks)
  - [19.7 WPS tools](docs/wifi-stack-linux.md#197-wps-tools)
  - [19.8 Fuzzing and protocol-test tools](docs/wifi-stack-linux.md#198-fuzzing-and-protocol-test-tools)
  - [19.9 Blue-team and detection tooling](docs/wifi-stack-linux.md#199-blue-team-and-detection-tooling)
  - [19.10 Hardware: chipsets for monitor + injection](docs/wifi-stack-linux.md#1910-hardware-chipsets-for-monitor--injection)
  - [19.11 Distributions and toolkits](docs/wifi-stack-linux.md#1911-distributions-and-toolkits)
  - [19.12 Software libraries and the virtual lab](docs/wifi-stack-linux.md#1912-software-libraries-and-the-virtual-lab)
  - [19.13 The aircrack-ng suite, tool by tool](docs/wifi-stack-linux.md#1913-the-aircrack-ng-suite-tool-by-tool)
  - [19.14 Automated auditing: wifite](docs/wifi-stack-linux.md#1914-automated-auditing-wifite)
- [20. Debugging and Testing](docs/wifi-stack-linux.md#20-debugging-and-testing)
  - [20.1 Analyzing a capture](docs/wifi-stack-linux.md#201-analyzing-a-capture)
  - [20.2 Replaying 802.11 traffic](docs/wifi-stack-linux.md#202-replaying-80211-traffic)
  - [20.3 Debugging and testing the stack](docs/wifi-stack-linux.md#203-debugging-and-testing-the-stack)
- [21. Programming](docs/wifi-stack-linux.md#21-programming)
  - [21.1 Choosing an API](docs/wifi-stack-linux.md#211-choosing-an-api)
  - [21.2 C — list PHYs and interfaces over nl80211 (libnl)](docs/wifi-stack-linux.md#212-c--list-phys-and-interfaces-over-nl80211-libnl)
  - [21.3 C++ — a monitor-mode frame survey (libpcap)](docs/wifi-stack-linux.md#213-c--a-monitor-mode-frame-survey-libpcap)
  - [21.4 Rust — interface and link info over nl80211](docs/wifi-stack-linux.md#214-rust--interface-and-link-info-over-nl80211)
  - [21.5 Go — scan and station info (mdlayher/wifi)](docs/wifi-stack-linux.md#215-go--scan-and-station-info-mdlayherwifi)
  - [21.6 Node.js — list Wi-Fi access points via NetworkManager (D-Bus)](docs/wifi-stack-linux.md#216-nodejs--list-wi-fi-access-points-via-networkmanager-d-bus)
  - [21.7 Python — scan, a security monitor, and a frame sniffer](docs/wifi-stack-linux.md#217-python--scan-a-security-monitor-and-a-frame-sniffer)
  - [21.8 Shell — recon, audit and a monitor-mode IDS](docs/wifi-stack-linux.md#218-shell--recon-audit-and-a-monitor-mode-ids)
  - [21.9 The security toolkit](docs/wifi-stack-linux.md#219-the-security-toolkit)
- [22. Kernel Development](docs/wifi-stack-linux.md#22-kernel-development)
- [23. Links and Standards](docs/wifi-stack-linux.md#23-links-and-standards)
- [Annex A. Glossary](docs/wifi-stack-linux.md#annex-a-glossary)
- [Annex B. Command-Line Refcards](docs/wifi-stack-linux.md#annex-b-command-line-refcards)
  - [B.1 iw — the nl80211 front end](docs/wifi-stack-linux.md#b1-iw--the-nl80211-front-end)
  - [B.2 wpa_supplicant / wpa_cli / wpa_passphrase](docs/wifi-stack-linux.md#b2-wpa_supplicant--wpa_cli--wpa_passphrase)
  - [B.3 iwd / iwctl](docs/wifi-stack-linux.md#b3-iwd--iwctl)
  - [B.4 NetworkManager / nmcli / nmtui](docs/wifi-stack-linux.md#b4-networkmanager--nmcli--nmtui)
  - [B.5 rfkill / ip (link and radio state)](docs/wifi-stack-linux.md#b5-rfkill--ip-link-and-radio-state)
  - [B.6 ethtool / macchanger (driver and MAC)](docs/wifi-stack-linux.md#b6-ethtool--macchanger-driver-and-mac)
  - [B.7 Regulatory: iw reg, the kernel regdb](docs/wifi-stack-linux.md#b7-regulatory-iw-reg-the-kernel-regdb)
  - [B.8 Legacy Wireless Extensions (iwconfig, iwlist)](docs/wifi-stack-linux.md#b8-legacy-wireless-extensions-iwconfig-iwlist)
  - [B.9 hostapd / hostapd_cli](docs/wifi-stack-linux.md#b9-hostapd--hostapd_cli)
  - [B.10 aircrack-ng suite ⚠](docs/wifi-stack-linux.md#b10-aircrack-ng-suite-authorized-testing-onlywarn)
  - [B.11 hcxdumptool / hcxpcapngtool / hashcat ⚠](docs/wifi-stack-linux.md#b11-hcxdumptool--hcxpcapngtool--hashcat-authorized-testing-onlywarn)
  - [B.12 reaver / bully / wash (WPS) ⚠](docs/wifi-stack-linux.md#b12-reaver--bully--wash-wps-authorized-testing-onlywarn)
  - [B.13 mdk4 ⚠](docs/wifi-stack-linux.md#b13-mdk4-authorized-testing-onlywarn)
  - [B.14 bettercap (Wi-Fi) ⚠](docs/wifi-stack-linux.md#b14-bettercap-wi-fi-authorized-testing-onlywarn)
  - [B.15 wifite ⚠](docs/wifi-stack-linux.md#b15-wifite-authorized-testing-onlywarn)
  - [B.16 kismet ⚠](docs/wifi-stack-linux.md#b16-kismet-authorized-testing-onlywarn)
  - [B.17 tcpdump (Wi-Fi) ⚠](docs/wifi-stack-linux.md#b17-tcpdump-wi-fi-authorized-testing-onlywarn)
  - [B.18 tshark / dumpcap (Wi-Fi) ⚠](docs/wifi-stack-linux.md#b18-tshark--dumpcap-wi-fi-authorized-testing-onlywarn)
  - [B.19 editcap / mergecap / capinfos (pcap toolkit)](docs/wifi-stack-linux.md#b19-editcap--mergecap--capinfos-pcap-toolkit)
  - [B.20 tcpreplay (Wi-Fi) ⚠](docs/wifi-stack-linux.md#b20-tcpreplay-wi-fi-authorized-testing-onlywarn)
  - [B.21 Scapy 802.11 ⚠](docs/wifi-stack-linux.md#b21-scapy-80211-authorized-testing-onlywarn)
  - [B.22 Which tool for which task](docs/wifi-stack-linux.md#b22-which-tool-for-which-task)
- [Annex C. 802.11 Frame Types and Subtypes](docs/wifi-stack-linux.md#annex-c-80211-frame-types-and-subtypes)
- [Annex D. Channel and Frequency Quick Reference](docs/wifi-stack-linux.md#annex-d-channel-and-frequency-quick-reference)
- [Annex E. nl80211 Command Cheat Sheet (for the C/Go/Rust examples)](docs/wifi-stack-linux.md#annex-e-nl80211-command-cheat-sheet-for-the-cgorust-examples)

</details>

### Handbook layout

| Path | Contents |
|---|---|
| `docs/wifi-stack-linux.md` | **source of the document** (pandoc Markdown) |
| `docs/wifi-stack-linux.pdf` | generated PDF |
| `docs/build-pdf.sh` | Markdown → PDF pipeline (diagrams, include-code, pandoc, Chrome/WeasyPrint) |
| `docs/style.css` | print stylesheet |
| `docs/diagrams/*.dot` | Graphviz diagrams (stack, frames, topologies, security, IDS) |
| `docs/diagrams/*.seq` | sequence diagrams (connect, EAP, 4-way handshake), rendered by `docs/mkseq.py` |
| `docs/mkillust.py` | radio/PHY illustrations (bands, channels, widths, OFDMA, MIMO, PPDU) |
| `examples/c/` | `nl80211-dump` — list interfaces over nl80211 (libnl) |
| `examples/cpp/` | `wifi-survey` — monitor-mode frame survey (C++23 + libpcap) |
| `examples/rust/` | `wifi-info` — interface/station info over nl80211 (`nl80211` crate) |
| `examples/go/` | `wifi-scan` — link/station info over nl80211 (`mdlayher/wifi`) |
| `examples/nodejs/` | `wifi-scan` — list access points via the NetworkManager D-Bus API |
| `examples/python/` | `wifi-scan` (iw parse), `beacon-sniff` (Scapy), **`wifi-monitor`** (evil-twin/downgrade IDS) |
| `examples/shell/` | **`wifi-recon`**, **`wifi-audit`** (hardening audit), **`wifi-ids`** (monitor-mode IDS) |
| `examples/tools/` | one script per CLI tool group (`iw`, `wpa_supplicant`, `hostapd`, `iwd`, `nmcli`, rfkill/regulatory, legacy WEXT, monitor/capture) with real lab output |
| `examples/stack/` | stack introspection (modules, `/sys/class/ieee80211`, debugfs, nl80211 family, association trace, D-Bus trees) |
| `examples/drivers/` | `mac80211_hwsim` modinfo/params, `iw list` capabilities, multi-radio, sysfs/ethtool |
| `examples/frames/` | generate + capture 802.11 traffic and decode each frame type; sample pcapng |
| `examples/capture/` | monitor capture, pcap analysis and **replay** (Scapy/aireplay); sample pcapng |
| `examples/crypto/` | show the negotiated cipher/AKM, the 4-way/SAE handshake lines, `/proc/crypto`; a KDF demo |
| `examples/auth/` | WPA2/WPA3 + enterprise EAP (hostapd EAP server, FreeRADIUS chain), WPS-PBC; throw-away test certs |
| `examples/config/` | procfs/sysfs/debugfs audit + four hardened `sysctl.d` profiles, modprobe + systemd drop-ins |
| `examples/modes/` | bring up each operating mode (AP, station, IBSS, mesh, monitor, P2P, OCB, 4addr/WDS) |
| `examples/security/` | defensive demos against the lab's own AP (handshake capture + crack, deauth/rogue-AP detection) |
| `lab/` | reproducible lab: Dockerfile (Linux 7.3.8 + `mac80211_hwsim`), kernel fragment, virtme-ng VM, helpers |
| `results/` | real captured output of the example scripts, grouped by area |

### Building the PDF

```sh
make                   # or: docs/build-pdf.sh docs/wifi-stack-linux.md docs/wifi-stack-linux.pdf
```

Requirements: pandoc, Graphviz (`dot`), Python 3, and Google Chrome/Chromium
(or WeasyPrint with `PDF_ENGINE=weasyprint`). The pipeline renders the diagrams,
inlines each `<!-- include-code -->` with the current example file, converts to
self-contained HTML, and prints to PDF.

### Building the examples

```sh
make examples CXX=g++-14     # C (libnl), C++23 (libpcap), Rust, Go — each skipped if its toolchain is missing
make lint                    # shellcheck, Python byte-compile, node --check
```

| Language | Needs |
|---|---|
| C | gcc/clang, `libnl-genl-3-dev` (Debian) / `libnl3-devel` (Fedora) |
| C++23 | GCC 14+ / Clang 18+ (`<print>`), `libpcap-dev` |
| Rust | Rust 1.75+ (`nl80211` crate) |
| Go | Go 1.22+ (`github.com/mdlayher/wifi`) |
| Node.js | Node 18+, `npm install` (dbus-next), a running NetworkManager |
| Python | Python 3.10+; `scapy` for `beacon-sniff.py` |

### Reproducible lab

Every captured output in the document comes from a software-only lab — no Wi-Fi
hardware and no real radio. `lab/` builds a Docker image (Debian trixie + Linux
7.3.8) whose kernel has **`mac80211_hwsim`**, the virtual-radio driver: it
creates several soft radios that associate over a shared software medium, so
scanning, WPA2/WPA3-SAE/OWE, PMF, hostapd APs, monitor mode, frame injection,
802.11s mesh and the EAP/RADIUS path all run with no hardware.

```sh
make lab-image              # build lab/wifi:7.3 (Linux 7.3.8 + mac80211_hwsim)
make lab                    # run every examples/*/run.sh in the VM, collect results/
make lab EX="capture auth"  # run only selected areas
```

What is real: the whole control plane, the handshakes and the tooling. What is
synthetic: there is no PHY, so bitrates/MCS, RSSI/noise and most radiotap signal
fields are emulated, and DFS/radar and real TX-power enforcement do not occur —
the document labels these throughout.

### Scope and ethics

Chapters 17–19 and the security examples cover monitor mode, injection and the
attack/detection landscape. They are for operating, testing and defending
networks **you own or are authorized to assess**. Capturing or injecting traffic
on networks you do not control is, in most jurisdictions, illegal.

What was verified while writing this edition: all diagrams render; the Rust crate
and the Go module build; Node, Python and all shell scripts (including every
`examples/*/` lab script) pass `--check`/`py_compile`/`shellcheck` via
`make lint`; the PDF builds (196 pp) with every listing inlined; and every
captured listing was produced in the `mac80211_hwsim` lab. The C (libnl) and
C++23 (libpcap, needs GCC 14+) examples were syntax-reviewed where the
toolchain/headers were not installed on the build host.
