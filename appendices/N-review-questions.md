# N. Final assessment

Each module ends with its own review questions and answers. This appendix is a cross-module assessment: twenty questions, one hour, closed book. The answers follow, with the modules to reread.

## Questions

1. A frame is captured on a monitor interface with a wrong sequence. Which component assigned its sequence number?
2. `iw dev wlan0 connect` works on one device and fails with "operation not supported" on another. What differs?
3. Why can a scan started by one program appear in the output of another?
4. A driver callback calls `msleep()` and lockdep complains. Which two callbacks of `ieee80211_ops` could it be?
5. Which event proves that keys were installed before the port was opened?
6. Throughput is halved on an 80 MHz channel although RSSI is excellent. Name two measurements to make before changing any setting.
7. Why does the reorder buffer add latency when one frame is lost?
8. Two stations share an AP, one at 6 Mb/s and one at 1.2 Gb/s. What does airtime fairness change for each?
9. A two-link client listens to beacons on one link only. How does it learn that the other link changed?
10. Why is a packet number kept per link for group frames in MLO?
11. A battery device wakes ten times per second while idle. Which three causes do you check first?
12. Your AP cannot use channel 52 for a minute after start. Why?
13. A customer wants a web page to choose the country. What do you answer?
14. Name one advantage and one drawback of SoftMAC for a security team.
15. What does an IOMMU protect against, and what does it not protect against?
16. WPA3 transition mode is active. What can an active attacker still do?
17. Why is `ca_cert` alone not enough when it points to a public certificate authority?
18. A frame arrives unprotected from an authenticated client. In which cases may the kernel accept it?
19. A regression appears in 6.12.90 but not in 6.12.89. How do you find the commit without radio hardware?
20. Which files belong in the SBOM of a Wi-Fi product besides the kernel?

## Answers

1. mac80211 in the late handler `ieee80211_tx_h_sequence()`, or the device with encapsulation offload. (8)
2. Whether the driver implements `connect` or `auth` and `assoc`, and which SME is in use. (6)
3. cfg80211 keeps one BSS table per device and announces results on the `scan` multicast group. (6)
4. Any atomic one: `tx`, `wake_tx_queue`, `sta_notify`, `set_tim`, `link_sta_rc_update`. (5, 17)
5. The trace shows `drv_set_key` before `drv_sta_state` to `AUTHORIZED`. (7)
6. Channel occupancy (`iw survey dump`) and retry rate or MCS (`iw station dump`). CPU and bus load also count. (21, 22)
7. Later frames wait for the missing one until it arrives, the window moves, or the timeout expires. (9)
8. The slow one keeps its share of time, not of packets; the fast one gets most of the throughput back. (10)
9. The beacon of one link carries change information about the other affiliated APs, in the reduced neighbor report and the multi-link element. (12)
10. Each link has its own group key, so each needs its own replay counter. The pairwise key is common to all links. (12, 19)
11. DTIM period and listen interval, group traffic (ARP, mDNS), and an application or keepalive that sends. (13)
12. Channel 52 is a DFS channel: the AP must listen for radar during the channel availability check. (14)
13. No for a consumer product: the radio must stay within its approval. The country comes from provisioning or the network, and the driver enforces its limits. (14, 23)
14. For example: MLME code open to audit and patching, against a larger parser in the kernel. (1, 20)
15. It restricts the memory that the device can reach. It does not prevent the firmware from sending malicious frames or descriptors to the driver. (16, 20)
16. Present a WPA2-only copy of the network, and attack the passphrase offline against clients that accept it. PMF is not guaranteed for WPA2 clients. (19)
17. Any server with a certificate from the same authority is accepted: the name must be checked too. (19)
18. Before keys exist, EAPOL frames, and when the network is open. With keys, data must be protected, and with PMF so must robust management frames. (9, 19)
19. `git bisect` with an automated `mac80211_hwsim` test in a VM, if the bug is above the driver. (24)
20. Radio firmware and board data, `regulatory.db`, daemons, their TLS library, and out-of-tree modules. (20, 23)
