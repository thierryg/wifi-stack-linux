---
module: 12
title: Wi-Fi 7 MLO and the road to Wi-Fi 8
part: III
minutes: 105
slides: 25
labs: L11
kernel: 7.3
---

## What changes when one connection uses several links? {.talk}

After this module you can:

- explain which state belongs to the connection and which to a link
- follow a multi-link association, its keys, and its sequence numbers
- write driver or netlink code that is correct with one link or several
- judge a Multi-Link Operation (MLO) support claim, for a driver or a daemon

::: notes
For twenty years, Linux could assume that one interface had one channel, one BSSID, and one peer address per station. MLO breaks this assumption everywhere at once: in mac80211, in the drivers, in nl80211, in the daemons, and in every tool that prints "the" channel.

The question to repeat on every slide is: *is this per connection or per link?* Channel, signal, beacon, and group key are per link. Pairwise key, sequence number, Block Ack session, and IP address belong to the connection. When you know the answer, you can predict the location of the field in the kernel.

The module starts with the radio features of 802.11be, spends most of its time on MLO, and ends with 802.11bn, the draft behind the name Wi-Fi 8. Version claims were checked against kernel headers from 6.1 to 7.4.
:::

## 802.11be adds width, density, and flexibility

| Feature | Meaning | Linux name |
|---|---|---|
| 320 MHz | double width, 6 GHz band only | `NL80211_CHAN_WIDTH_320` |
| 4096-QAM | 12 bits per symbol, MCS 12 and 13 | `NL80211_RATE_INFO_EHT_MCS` |
| Multi-RU | several resource units for one station | `NL80211_RATE_INFO_EHT_RU_ALLOC` |
| Puncturing | skip busy 20 MHz parts of a wide channel | `punctured` in `cfg80211_chan_def` |
| 1024-frame Block Ack | larger window | `IEEE80211_MAX_AMPDU_BUF_EHT` |

::: notes
In the source, 802.11be is always called EHT, for Extremely High Throughput.

4096-QAM adds 20% over 1024-QAM and needs a very clean signal, in practice the same room. 320 MHz doubles the rate and halves the power density, and there are only a few such channels where the full 6 GHz band is open. In Europe, with 480 MHz available, there is one.

Puncturing is the most useful feature in dense places. Without it, one busy 20 MHz channel makes a device fall back to a narrower width. The bitmap has one bit per 20 MHz, from the lowest frequency.

::: older
Puncturing entered nl80211 in 6.3 as a separate attribute. Since 6.9, the bitmap is part of the channel definition in the kernel, so code that compares two channel definitions also compares the puncturing.
:::
:::

## An MLD is one MAC with several radios below it

| Term | Meaning | Address |
|---|---|---|
| Multi-link device (MLD) | the logical device, with one interface to IP | MLD address |
| Affiliated AP | one BSS of an AP MLD, on one channel | link address = BSSID |
| Affiliated STA | the client's side of one link | link address |
| Link ID | 0 to 14, chosen by the AP MLD | none |

::: notes
The upper layers see one device. The bridge, the ARP cache, and the DHCP server only know the MLD address. The link addresses exist on the air and in the driver.

An affiliated AP is a complete BSS. It sends its own beacon, and an older client can associate with it without knowing about MLO. That is how one access point serves both kinds of clients.

The link ID is assigned by the access point and valid inside this AP MLD. It is not an index into the client's radios. Link 0 is not always 2.4 GHz, and the IDs can have gaps. `IEEE80211_MLD_MAX_NUM_LINKS` is 15, and value 15 is reserved.

::: security
A client now has several addresses on the air. Allow lists, intrusion detection, and logs that match on one MAC address must learn to correlate link addresses with the MLD address, or they report one client as several.
:::
:::

## The operating mode decides what may overlap {.talk}

![I09. STR, NSTR, and EMLSR: what a station can do on two links at once](../illustrations/I09-mlo-timelines.svg)

::: notes
*STR* means simultaneous transmit and receive. The links are far enough apart in frequency, and the filters are good enough, that they work independently. This is the case that adds throughput.

*NSTR* is the opposite: transmitting on one link disturbs reception on the other. 5 GHz and the lower 6 GHz band in one small device are a typical pair. The station must align its transmissions. The capability is announced per pair of links.

*EMLSR*, enhanced multi-link single radio, is the common choice for clients. The device listens on both links with few antenna chains. When the access point sends an initial control frame, all chains move to that link for the data. It gains latency and reliability, not peak rate. *EMLMR* is the variant for multi-radio devices that move chains between links.

A client therefore profits from MLO even with one full radio: it uses whichever link is free first. The drawing is schematic. The real delays are announced in the EML capabilities as padding and transition delay.
:::

## Four elements carry the multi-link information

| Element | Where | Content |
|---|---|---|
| Reduced Neighbor Report (RNR) | beacon, probe response | channel, BSSID, and link ID of the other links |
| Basic Multi-Link | beacon, association, authentication | MLD address, capabilities, per-link profiles |
| Reconfiguration Multi-Link | beacon, action frames | links being removed or added |
| TID-to-Link Mapping (TTLM) | beacon, association, action frames | which TIDs may use which link |

::: notes
A beacon must stay small, so it does not describe the other links completely. The RNR gives a pointer: there is another access point of the same MLD on this channel. A client that wants the details sends a *multi-link probe request*, and the response contains a complete profile for each link.

A per-station profile uses inheritance. Elements that are identical to those of the transmitting link are left out. A parser must therefore rebuild the elements of each link from two sources. In Linux, `cfg80211_defragment_element()` and the functions around it do this work, and cfg80211 creates one BSS entry per link.

::: security
Nested, fragmented, and inherited elements are a difficult input for a parser, and beacons are not authenticated. hostapd 2.12.1 fixed a read beyond the buffer in the parsing of link reconfiguration. Fuzz this code first (Module 21).
:::
:::

## One association request sets up all links {.talk}

![D28. Multi-link association with SAE on two links](../diagrams/D28-multi-link-association.mmd)

::: notes
Everything before the data happens on one link, the *association link*. The request contains a Basic Multi-Link element with one profile for each additional link. The response contains a status for each of them. A link can be refused while the association succeeds.

`ieee80211_rx_mgmt_assoc_resp()` checks that the response contains a Multi-Link element and that its MLD address is the expected one. If not, the association fails. Then `ieee80211_mgd_setup_link_sta()` prepares the station state for each accepted link.

After the association, mac80211 has all accepted links in `valid_links`, but only the association link in `active_links`. Activating the others is the driver's decision. Some wait until the station is authorized: `mac80211_hwsim` does, while `ath12k` activates its partner links at association.

This explains a frequent support question: the association reports two links, and all traffic uses one. Both facts are normal. Whether a second link becomes active depends on the driver and the load.
:::

## One pairwise key, but a group key for every link

| Key | Scope | Delivered |
|---|---|---|
| PMK, PTK | MLD to MLD | derived with the MLD addresses |
| GTK, IGTK, BIGTK | one link | message 3, one MLO key data element per link |
| Packet number of the PTK | shared by all links | increases across links |
| `key->conf.link_id` | -1 for pairwise, link ID for group keys | |

::: notes
A frame may be sent on link 0 and retried on link 1. If each link had its own pairwise key, a retry would need a new encryption. So the pairwise key belongs to the MLD, and its packet number (PN) is common to all links. For data frames, the additional authenticated data uses the MLD addresses, which keeps the encrypted frame valid on any link.

Group keys are different. Each affiliated access point also serves clients without MLO, so it keeps the group key of an ordinary BSS. The station receives one key per link, in the MLO GTK, IGTK, and BIGTK key data elements (types 16 to 18).

::: security
The shared packet number must never repeat, whatever link is used. A driver that assigns the PN in per-link hardware counters would break the encryption. For the same reason, an access point must rekey the group key of *each* link. hostapd 2.12 contains fixes for group rekeying with MLO.
:::
:::

## The kernel splits every object into MLD and link {.talk}

![D27. The MLD object model in mac80211](../diagrams/D27-mld-object-model.mmd)

::: notes
Read the diagram in two rows. The upper row is your own side: the interface (`ieee80211_sub_if_data`, with the driver's view `ieee80211_vif`) and its links. The lower row is the peer: the station (`sta_info`) and its links.

Each link object exists twice, once for mac80211 and once for the driver. `ieee80211_link_data` is private to mac80211 and points to `ieee80211_bss_conf`, which drivers see. `link_sta_info` is private, and its `pub` pointer leads to `ieee80211_link_sta`.

Now apply the question of this module. The fields of the peer's `sta_info` that stay in the MLD object are the pairwise keys, the transmit sequence numbers, and the aggregation state. The `txq` queues also stay there: a packet is queued for a station and a TID, not for a link. Rate capabilities, bandwidth, and signal are in the link objects.

These structures are *in-kernel API*. Per-link objects are protected by the wiphy mutex and RCU.
:::

## Four bitmaps describe the links of an interface

```c
/* include/net/mac80211.h, Linux 7.3, abridged */
struct ieee80211_vif {
	enum nl80211_iftype type;
	struct ieee80211_vif_cfg cfg;		/* per MLD: AID, ARP, SSID */
	struct ieee80211_bss_conf bss_conf;	/* default link */
	struct ieee80211_bss_conf __rcu *link_conf[IEEE80211_MLD_MAX_NUM_LINKS];
	u16 valid_links, active_links, dormant_links, suspended_links;
	struct ieee80211_neg_ttlm neg_ttlm;
	u8 addr[ETH_ALEN] __aligned(2);
	/* ... */
};
```

| Bitmap | Set when |
|---|---|
| `valid_links` | the link was accepted at association |
| `active_links` | the driver uses it; it has a channel context |
| `dormant_links` | a TTLM leaves it without any TID |

::: notes
`suspended_links` is the subset of the dormant links that a *negotiated* mapping disabled, as opposed to one advertised by the access point. mac80211 needs the difference when the negotiated mapping ends.

`ieee80211_vif_usable_links()` returns the valid links that are not dormant. This is the set a driver may choose from.

On an access point, all valid links are active. The bitmaps differ only on a station.

The bitmaps have different ages. `valid_links` and `active_links` exist in 6.1. `dormant_links` came in 6.5 and `suspended_links` in 6.9. Code that must build on 6.1 cannot assume the last two.

::: pitfall
`valid_links == 0` does not mean "no connection". It means that the interface does not use MLO. This is the test inside `ieee80211_vif_is_mld()`.
:::
:::

## Without MLO, everything lives in the default link

```c
/* Pattern for code that must work in both cases (illustrative) */
for (link_id = 0; link_id < IEEE80211_MLD_MAX_NUM_LINKS; link_id++) {
	link_conf = link_conf_dereference_protected(vif, link_id);
	if (!link_conf)
		continue;
	/* use link_conf, never vif->bss_conf */
}
```

- Without MLO, `link_conf[0]` points to `vif->bss_conf`, and `link[0]` to `deflink`
- With MLO, the links are separate allocations, and `deflink` is not a real link
- Code that reads `vif->bss_conf` directly works until the first MLO connection

::: notes
The default link is a compatibility measure. When MLO was added, all existing drivers used `vif->bss_conf` and the station's capabilities directly. Moving these fields into an embedded `deflink` allowed a mechanical change of all drivers, and the memory layout without MLO stayed simple.

The cost is a class of silent errors. With an MLO connection, `vif->bss_conf` still exists and contains plausible, unused values. A read gives a channel of NULL or a zero address and no warning.

When you review a driver patch, search for `bss_conf.` and `deflink.` The rule is simple: a driver that sets `WIPHY_FLAG_SUPPORTS_MLO` uses neither, except in paths that are explicitly for non-MLO interfaces.

The same applies to user space. A tool that expects the channel in the interface attributes finds none for an MLO interface. The Wireless Extensions interface returns nothing at all for such devices.
:::

## Changing links is a sequence, not a flag

| Step for 0x01 → 0x10 | Driver callback |
|---|---|
| Add the new link next to the old one | `change_vif_links(0x11)` |
| Move the channel | `unassign_vif_chanctx(link 0)`, `assign_vif_chanctx(link 4)` |
| Prepare the peer | `change_sta_links(0x11)` |
| Exchange group keys | `set_key` for each link |
| Remove the old link | `change_sta_links(0x10)`, `change_vif_links(0x10)` |

::: notes
`ieee80211_set_active_links()` runs this sequence, and the comment above its declaration in `include/net/mac80211.h` documents it. It needs the wiphy mutex and may sleep. From a receive path or an interrupt, a driver uses `ieee80211_set_active_links_async()`.

The order has a reason. The old and the new link exist together for a moment, so the pairwise state and the queues are never without a link. Group keys are per link, so they must be removed and added.

A device that cannot hold two channel contexts sees the channel leave before the new one arrives. That is why the channel step comes between the two link steps.

Without a driver, you can trigger this sequence through the file `active_links` in the debugfs directory of the interface (*debug only*). Lab L11 uses hwsim, where this is safe to try. On real hardware, the driver may refuse a combination in `.can_activate_links`, which exists since 6.8.
:::

## A valid link is inactive, active, or dormant

![D29. Link states of a station interface](../diagrams/D29-link-states.dot)

::: notes
A link starts as *valid and inactive*, except for the association link, which is active at once. The driver decides about the transition between inactive and active, for example because of load, signal, or coexistence with Bluetooth.

*Dormant* is not the driver's choice. The access point says, through a TID-to-link mapping, that no traffic may use the link. An operator may want to save power or prepare maintenance. The link remains part of the association, and the station must not use it.

Removal is different. A link that is removed disappears from `valid_links`, and user space gets `NL80211_CMD_LINKS_REMOVED`. If the last link disappears, mac80211 disconnects.

When you read a log, always ask which of these transitions happened. "Link 1 went away" can be power saving in the driver, a mapping from the access point, or a removal. The three have different owners.
:::

## nl80211 nests link attributes, and statistics follow

| Need | Interface | Since |
|---|---|---|
| Name a link | `NL80211_ATTR_MLO_LINK_ID` | 6.1 or earlier |
| List of links | `NL80211_ATTR_MLO_LINKS`, one nest per link | 6.1 or earlier |
| Peer's MLD address | `NL80211_ATTR_MLD_ADDR` | 6.1 or earlier |
| Per-link station statistics | in station information | 6.17 |
| Per-link messages in a dump | `…_STA_DUMP_LINK_STATS` | 7.3 |

::: notes
All of these are *stable UAPI*. An application that ignores the attributes still works, but it sees totals. That is the danger of monitoring tools written before MLO: one signal value cannot describe two links.

The kernel collects statistics per link and combines them for the MLD. Counters are added. Signal cannot be added, so `cfg80211_sta_set_mld_sinfo()` reports the *best* link, and a dying second link stays invisible.

The per-link dump of 7.3 must be requested with the flag `NL80211_ATTR_STA_DUMP_LINK_STATS`. The kernel then sends one message with the aggregate and one message for each active link. It is opt-in because the data of many stations with several links does not fit into the messages that older programs expect.

`wpa_cli mlo_status` shows the links from the point of view of the supplicant: link ID, frequency, BSSID, and own link address. Compare it with the kernel's list when they seem to disagree.
:::

## Addresses are translated at the edge of the driver

| Place | Address in the 802.11 header |
|---|---|
| Queue in mac80211, transmit | MLD addresses |
| On the air | link addresses |
| Receive handlers in mac80211 | MLD addresses again |
| Additional data for encrypted data frames | MLD addresses |

::: notes
On transmit, mac80211 does not know the link when it builds the header, unless the frame is bound to one. The driver or the firmware chooses the link and writes the link addresses. `mac80211_hwsim` does it in its transmit function, and it is the shortest example to read.

On receive, mac80211 translates back before the receive handlers run, in `net/mac80211/rx.c`. It does this only for unicast frames from a multi-link station. Beacons and probe responses keep their addresses, because they describe a link.

For management frames, the encryption uses the link addresses. mac80211 therefore saves the original addresses in `rx->link_addrs` before it translates.

::: pitfall
A capture on the interface shows MLD addresses, and a monitor capture shows link addresses. A filter with the wrong one gives an empty capture, and it looks like a radio problem.
:::
:::

## Sequence numbers and reordering belong to the MLD

- One transmit sequence per peer and TID: `sta->tid_seq[]`, shared by all links
- One Block Ack session and one reorder window per TID, across links
- A slow link delays frames that already arrived on the fast one
- Group frames are copied to each link with the *same* sequence number

::: notes
One sequence space makes retransmission on another link possible. The receiver sorts frames from all links with one window. The window must be large enough for the difference in delay between the links, one reason for the 1024-frame window of 802.11be.

The third point is head-of-line blocking. Suppose link 0 loses a frame and needs 5 ms to retry it. Everything that link 1 delivered in the meantime waits in the reorder buffer. Aggregated throughput can rise while the latency at the 99th percentile gets worse.

For group frames, `ieee80211_mlo_multicast_tx()` sends one copy per active link of the access point, with numbers from `mld_mcast_seq`. A station that listens on two links gets the frame twice. `ieee80211_rx_h_check_dup()` keeps the last number and drops the second copy. Hardware that makes the copies itself sets `MLO_MCAST_MULTI_LINK_TX`.
:::

## The access point can remove, add, or silence links

| Mechanism (first release) | Started by | Entry in `mlme.c` |
|---|---|---|
| Link removal, beacon countdown (6.5) | access point | `ieee80211_ml_reconfiguration` |
| Advertised TTLM (6.7) | access point | `ieee80211_process_adv_ttlm` |
| Negotiated TTLM (6.9) | either side | `ieee80211_process_neg_ttlm_req` |
| Link reconfiguration (6.14) | station | `ieee80211_mgd_assoc_ml_reconf` |

::: notes
Link removal is announced in the beacon with a countdown. mac80211 takes the shortest timer, and when it ends, it activates a remaining link if necessary, removes the link, and tells user space.

An advertised TTLM can only switch a link on or off for all TIDs. A negotiated TTLM can be finer, but the driver must accept it in `.can_neg_ttlm`. Most drivers accept only a mapping that uses the same links for all TIDs.

Link reconfiguration lets a station add or remove links without a new association. User space starts it with `NL80211_CMD_ASSOC_MLO_RECONF`. The frames are protected, and new links need their group keys in the response.

::: security
Removal and advertised mappings come in beacons. Without beacon protection, a forged beacon can take links away from a client. That is a denial of service that does not look like a deauthentication. Enable beacon protection and log `NL80211_CMD_LINKS_REMOVED`.
:::
:::

## One wiphy can contain several radios

```c
/* include/net/cfg80211.h, Linux 7.3 */
struct wiphy_radio {
	const struct wiphy_radio_freq_range *freq_range;
	int n_freq_range;

	const struct ieee80211_iface_combination *iface_combinations;
	int n_iface_combinations;

	u32 antenna_mask;
};
```

- MLO needs all links in one wiphy, but the radios remain separate
- Limits on channels and interfaces apply per radio (since 6.11)
- Users in 7.3: `ath12k`, `mt7996`, `mac80211_hwsim`

::: notes
A tri-band access point used to appear as three wiphys, one per radio. That does not work with MLO, because an interface belongs to one wiphy and its links use all the radios. The solution was to merge the radios into one wiphy and to describe them in an array.

Interface combinations changed with it. The old limit "at most one channel" would be wrong for the device as a whole. Now each radio has its own combinations, and `cfg80211_iter_combinations()` takes a radio index. When mac80211 creates a channel context, `ieee80211_find_available_radio()` searches for a radio that covers the frequency and has room.

The consequence for configuration scripts is visible: one phy with three bands can run three access points on three channels. A script that assumes "one phy, one channel" configures only one radio. Read `NL80211_ATTR_WIPHY_RADIOS`, and use `NL80211_ATTR_VIF_RADIO_MASK` (6.13) to restrict an interface.
:::

## MLO arrived in small steps over four years

| Release | Building block |
|---|---|
| 6.1 or earlier | link objects, `NL80211_CMD_ADD_LINK`, `ieee80211_set_active_links()` |
| 6.5, 6.7 | link removal by the AP, dormant links; advertised TTLM |
| 6.8, 6.9 | NSTR flags; negotiated TTLM |
| 6.11 | `struct wiphy_radio` |
| 6.14 | link reconfiguration, priority access (EPCS) |
| 6.17 | per-link station statistics |
| 7.0, 7.3 | `.set_eml_op_mode` for access points; opt-in per-link dump |

::: notes
The table shows the first release whose headers contain the symbol, checked in every release from 6.1 to 7.4. Work on MLO started before 6.1, which is the oldest kernel covered by this course. The headers of 7.4 add no new MLO building block.

An interface in a header does not mean a usable feature. In 6.1, only `mac80211_hwsim` sets `WIPHY_FLAG_SUPPORTS_MLO`. Real drivers followed later, and they needed several releases to become stable.

For a product, this has a practical meaning. A long-term kernel such as 6.6 or 6.12 contains only a part of the list, and fixes for MLO are difficult to backport because they touch many layers. If MLO is a requirement, start with the newest long-term kernel, 6.18, and check the driver's history after it.
:::

## Support depends on the driver, the role, and the firmware {.talk}

| Driver (7.3) | Station | Access point |
|---|---|---|
| `ath12k` | yes, if firmware allows | yes |
| `mt7996` | yes | yes, with EMLSR clients |
| `mt7925` | two links, if the chip allows | not advertised |
| `iwlwifi` mld | EMLSR, two active links | not advertised |
| `iwlwifi` mvm | EMLSR | not advertised |
| `rtw89` (8922A, 8922D) | up to two links | one link only |
| `mac80211_hwsim` | yes, `mlo=1` | yes |

::: notes
This table comes from reading the source, not from tests on hardware. The criterion is `WIPHY_FLAG_SUPPORTS_MLO`, plus the capabilities that the driver announces per interface type. The same set of drivers sets the flag in 7.3 and 7.4.

Several entries are conditional. `ath12k` needs a firmware and a group of radios that report the capability. `mt7925` reads a chip capability. `mt7996` is the only driver in 7.3 that implements `.set_eml_op_mode`, the callback an access point needs to serve EMLSR clients.

"Not advertised" means that we found no access point capability for MLO in the driver. The code of `iwlwifi` mld contains access point links, but nothing proves that an AP MLD works.

How do you verify a claim on your own device? Look for `MLO` support in `iw phy`, then read the extended capabilities per interface type. Then connect, activate two links, and compare the counters of both links under load. An association with two links proves little.
:::

## Daemons and hwsim have limits of their own

| Component | State |
|---|---|
| wpa_supplicant, hostapd 2.11 | first support, called "preliminary" |
| wpa_supplicant, hostapd 2.12 | more complete; use 2.12.2 for the security fixes |
| hostapd build | needs `CONFIG_IEEE80211BE=y`, off in `defconfig` |
| iwd 3.12 | no MLO |
| `mac80211_hwsim` | several active links, TTLM, link removal |
| `mac80211_hwsim` | *no* NSTR, *no* EMLSR behavior |

::: notes
In hostapd, an AP MLD is several BSS configurations with `mld_ap=1` and the same interface name. Each one is a link with its own channel.

hwsim announces EMLSR and EMLMR support for access points, but it does not simulate them. It sends frames alternately on all active links, without interference between them. This corresponds to STR operation. It has no `.set_eml_op_mode`, so a mode change by a client is not answered. It accepts a negotiated TTLM only if all TIDs use the same links.

So what can you test without hardware? Association, key delivery, address translation, activation, removal, mapping, and statistics: the complete control plane. What you cannot test is anything about time: throughput gain, switching delay, or alignment of links. A test that passes in hwsim says nothing about the radio.

**Lab L11** uses exactly the first list.
:::

## 802.11bn aims at reliability, not at peak rate {.talk}

| Goal in the project authorization | Compared with 802.11be |
|---|---|
| Throughput at a given signal level | +25% |
| Latency, 95th percentile | -25% |
| Lost MPDUs | -25% |

- Draft in December 2026: D2.20
- Planned: sponsor ballot in May 2027, final approval in May 2028
- Name in the source: UHR, *Ultra High Reliability*

::: notes
The goals mean "at least one mode of operation" that reaches each value. They are not a promise for every product.

The dates come from the timeline page of the IEEE 802.11 working group, version of December 22, 2026. The working group ballot on draft 2.0 closed in September 2026 with 77% approval and about 8000 comments. Draft 3.0 is planned for January 2027. Schedules of this kind usually move.

What is in the draft? *NPCA*, non-primary channel access: use the free part of a wide channel while the primary is busy. *DBE*, dynamic bandwidth expansion. *DPS*, dynamic power save. *ELR*, enhanced long range. *Co-BF* and *Co-SR*: neighboring access points coordinate beamforming or transmit power. There are also intermediate MCS values, so that the steps between rates are smaller.

Products sold as Wi-Fi 8 before the approval implement a draft. Ask which one.
:::

## UHR support in Linux is experimental

| Layer (7.4) | State |
|---|---|
| nl80211, cfg80211 | capabilities, rates, regulatory flag, NPCA and DBE |
| mac80211 | client association, NPCA, DBE, mode change frames |
| Drivers | `iwlwifi` mld, `mac80211_hwsim` only |
| hostapd, wpa_supplicant 2.12.2 | header copy only, no function |
| iwd 3.12 | none |

::: pitfall
The parser follows draft D1.3 in 7.3 and D1.5 in 7.4, and the layout of the UHR Operation element differs. Do not test one kernel against the other.
:::

::: notes
The first UHR symbols are in 7.0. NPCA and DBE followed in 7.2. The draft number can be found in the comments of `include/linux/ieee80211-uhr.h`, and that is the place to look after every kernel update.

What does this mean for a project? The mechanisms can be studied, and the capability negotiation can be tested in hwsim. But an element layout that changes from one release to the next is not something to ship. The kernel side is also behind the current draft, D2.20.

The nl80211 attributes are a stable interface once released, but the contents of raw elements that pass through them follow the draft. For a product, disable UHR explicitly: `NL80211_ATTR_DISABLE_UHR` exists for a connection.

Review this slide before each course: it will age faster than any other in this module.
:::

## Source walk: follow one link through mac80211

| Read | Question to answer |
|---|---|
| `link.c`: `ieee80211_vif_set_links()` | What happens to `deflink` when the first link appears? |
| `link.c`: `_ieee80211_set_active_links()` | Which callback comes first? |
| `mlme.c`: `ieee80211_ml_reconfiguration()` | Which timer wins with several links? |
| `rx.c`: search for "translate to MLD" | Why are beacons excluded? |
| `mac80211_hwsim_main.c`: `mac80211_hwsim_select_tx_link()` | How is the next link chosen? |

::: notes
The first four files are in `net/mac80211/`, the last one in `drivers/net/wireless/virtual/`.

Answers: the default link is no longer used for link 0, and separate objects are allocated. The first callback for a station without two links is `change_vif_links` with the union of the old and the new set. The shortest removal timer wins. Beacons describe a link, so their addresses must stay link addresses. hwsim chooses round robin: it starts after the last link it used and skips links that are inactive or have no channel.

For a real driver, continue with `drivers/net/wireless/ath/ath12k/mac.c`. Search for `change_vif_links`, and note how much of the code only maps between three objects: the mac80211 link, the radio, and the firmware's virtual device.
:::

## Common mistakes

- Reading `vif->bss_conf` or `deflink` in a driver that supports MLO
- Treating the link ID as a radio or band number
- Expecting the sum of all link rates from an EMLSR client
- Filtering a monitor capture with the MLD address
- Testing one link, then declaring MLO supported

::: notes
The third mistake is the most common in product discussions. An EMLSR client has one full radio. Its peak rate is that of one link. The gain is in access delay: it can use whichever channel is free first, and this shows in the distribution of latency under load, not in a speed test.

The second one produces errors that appear only with some access points. Use the frequency of the link when you need the band.

For an audit, add one more: an access point with three links has three beacons, three group keys, and three regulatory situations. A setting that was changed on one of them, for example management frame protection, may be missing on the others. Check each link.

**Lab L11** creates an MLO connection in the simulated testbed. You activate two links and read the statistics of each. Before you start, write down which counters you expect to increase.
:::

## Summary and review questions

MLO moves identity, keys, and ordering to the MLD, and leaves radio, beacon, and group keys on the link.

1. Which address does the IP stack see, and which appears on the air?
2. Why is there only one pairwise key?
3. An association shows two valid links and one active link. Is this an error?
4. What is a dormant link?
5. What does an EMLSR client gain?
6. Which MLO modes can hwsim not simulate?
7. Can kernels 7.3 and 7.4 test UHR against each other?

::: notes
**Answers**

1. IP sees the MLD address. The air carries the link addresses.
2. A frame must be able to move to another link for a retry without a new encryption. The packet number is shared as well.
3. No. Links start inactive, except the association link. The driver activates them.
4. A valid link that a TID-to-link mapping leaves without any TID.
5. Shorter access delay and better reliability. Its peak rate is that of one link.
6. NSTR interference and the radio sharing of EMLSR and EMLMR. hwsim behaves like STR.
7. Not reliably. They follow different drafts, and the layout of the UHR Operation element changed.

For discussion: your product manager wants "Wi-Fi 7 certified, with MLO" on kernel 6.6. Use the release table and the driver table to explain the risk, and propose two alternatives.
:::
