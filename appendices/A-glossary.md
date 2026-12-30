# A. Glossary

The module number points to the main explanation. Kernel names are in code font.

| Term | Meaning | Module |
|---|---|---|
| 4-way handshake | EAPOL exchange that proves knowledge of the PMK and derives the PTK | 19 |
| AC | Access category: voice, video, best effort, background | 10 |
| ACS | Automatic channel selection, done by hostapd or firmware | 15 |
| AFC | Automated frequency coordination, required for 6 GHz standard power in the US | 14 |
| AID | Association identifier that an AP assigns to a station | 13 |
| AKM | Authentication and key management suite, advertised in the RSN element | 19 |
| A-MPDU | Several MPDUs in one PHY frame, each with its own FCS | 11 |
| A-MSDU | Several MSDUs in one MPDU, with a single FCS | 11 |
| AQL | Airtime queue limits: caps the airtime pending in the device | 10 |
| BIGTK | Key that protects beacons | 19 |
| Block Ack | One acknowledgment for a window of frames | 11 |
| BSS, ESS | One AP and its stations; several BSSs that share an SSID | 3 |
| BSSID | MAC address that identifies a BSS | 3 |
| BTM | BSS transition management (802.11v), a roaming suggestion from the AP | 3 |
| CAC | Channel availability check: listening for radar before transmitting | 14 |
| CCMP, GCMP | AES-based authenticated encryption used by RSN | 19 |
| cfg80211 | Kernel configuration layer for every Wi-Fi device | 5 |
| Channel context | Channel in use by one or more interfaces: `ieee80211_chanctx_conf` | 7 |
| CoDel | Queue algorithm that controls delay rather than length | 10 |
| Control port | Path for EAPOL frames, closed to data until authorization | 7 |
| CQM | Connection quality monitoring events | 6 |
| CSA | Channel switch announcement | 7 |
| DFS | Dynamic frequency selection: radar avoidance on 5 GHz channels | 14 |
| DPP | Device provisioning protocol, marketed as Wi-Fi Easy Connect | 18 |
| DTIM | Beacon after which buffered group frames are sent | 13 |
| EAPOL | EAP over LAN; also carries the RSN handshakes | 19 |
| EDCA | Contention-based channel access with priorities | 3 |
| EHT, HE, VHT, HT | PHY generations 802.11be, ax, ac, n | 2 |
| EMLSR | One radio that listens on several links and transmits on one | 12 |
| FILS | Fast initial link setup (802.11ai) | 19 |
| FT | Fast BSS transition (802.11r) | 3 |
| FullMAC | Device that runs the MLME itself; the driver implements `cfg80211_ops` | 1 |
| GTK, IGTK | Group keys for data and for management frames | 19 |
| hwsim | `mac80211_hwsim`, the simulated radio driver | 4 |
| IBSS | Ad hoc network without an AP | 15 |
| Information element | Type-length-value field in a management frame | 3 |
| Link | One affiliated AP or station of an MLD: `ieee80211_link_data` | 12 |
| MBSSID | Several BSSs advertised in one beacon | 15 |
| MCS | Modulation and coding scheme index | 2 |
| MIC | Message integrity code | 19 |
| MLD, MLO | Multi-link device, multi-link operation (Wi-Fi 7) | 12 |
| MLME | MAC sublayer management entity: scan, authenticate, associate | 7 |
| MPDU, MSDU | Frame with an 802.11 header; payload handed to the MAC | 3 |
| NAN | Neighbor awareness networking, marketed as Wi-Fi Aware | 15 |
| NAV | Virtual carrier sense timer set from the duration field | 3 |
| nl80211 | Generic netlink family between user space and cfg80211 | 6 |
| NSS | Number of spatial streams | 2 |
| Nullfunc | Data frame without payload, used for power state and probing | 13 |
| OFDMA | Several stations share one PPDU on different resource units | 2 |
| OWE | Opportunistic wireless encryption, marketed as Enhanced Open | 19 |
| PMF | Protected management frames (802.11w) | 19 |
| PMK, PTK | Pairwise master key; transient key derived from it for one session | 19 |
| PN | Packet number: replay counter and nonce input | 8, 9 |
| PPDU | Complete PHY frame, with preamble | 2 |
| PSC | Preferred scanning channel in the 6 GHz band | 3 |
| Puncturing | Leaving out busy 20 MHz parts of a wide channel | 2 |
| Radiotap | Metadata header on captured and injected frames | 4 |
| RNR | Reduced neighbor report element | 3 |
| RSN | Robust security network: the framework behind WPA2 and WPA3 | 19 |
| RU | Resource unit, a group of OFDM subcarriers | 2 |
| SAE | Password authentication of WPA3-Personal | 19 |
| SA Query | Check that protects an existing association with PMF | 19 |
| SME | Station management entity: the part that chooses and drives a connection | 6 |
| SoftMAC | Device whose MLME runs in mac80211; the driver implements `ieee80211_ops` | 1 |
| STA | Station: any 802.11 device, in practice often a client | 3 |
| SU, MU | Single-user, multi-user transmission | 2 |
| TID | Traffic identifier, 0 to 15; 0 to 7 map to user priorities | 10 |
| TIM | Beacon bitmap of stations with buffered frames | 13 |
| TKIP | Obsolete cipher, do not use | 19 |
| TTLM | TID-to-link mapping | 12 |
| TU | Time unit of 1024 microseconds | 3 |
| TWT | Target wake time | 13 |
| TXOP | Transmit opportunity: time granted after winning the channel | 3 |
| txq | `ieee80211_txq`, intermediate queue per station and TID | 8 |
| UHR | Ultra high reliability, the 802.11bn (Wi-Fi 8) PHY and MAC generation | 12 |
| vif, wdev | Virtual interface in mac80211 (`ieee80211_vif`), in cfg80211 (`wireless_dev`) | 5 |
| wiphy | One Wi-Fi device in cfg80211: `struct wiphy` | 5 |
| WoWLAN | Wake on wireless LAN | 13 |
| WPS | Wi-Fi Protected Setup; disable it | 18 |
