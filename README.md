# Wi-Fi and IEEE 802.11 on GNU/Linux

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

## Contents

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

## Layout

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

## Building the PDF

```sh
make                   # or: docs/build-pdf.sh docs/wifi-stack-linux.md docs/wifi-stack-linux.pdf
```

Requirements: pandoc, Graphviz (`dot`), Python 3, and Google Chrome/Chromium
(or WeasyPrint with `PDF_ENGINE=weasyprint`). The pipeline renders the diagrams,
inlines each `<!-- include-code -->` with the current example file, converts to
self-contained HTML, and prints to PDF.

## Building the examples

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

## Reproducible lab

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

## Scope and ethics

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
