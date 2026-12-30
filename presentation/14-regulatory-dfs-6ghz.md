---
module: 14
title: Regulatory, DFS, and 6 GHz
part: III
minutes: 60
slides: 16
labs: L13
kernel: 7.3
---

## Who decides which channel and power are legal?

After this module you can:

- trace a channel flag back to the rule, the hint, and the database that set it
- predict the result of two conflicting country hints
- follow a DFS channel through its states and timers
- compare the 6 GHz rules of the EU, France, and the US
- explain why the country code is part of the compliance file

::: notes
Four parties claim to know: the regulator, the access point (AP) that broadcasts a country element, the driver or firmware, and the user who types a country code. The kernel combines them, and its general principle is that a combination may only become stricter.

This module gives rules, their sources, and what they mean for a product. It is engineering information, not legal advice. Your compliance team and your test laboratory have the last word on a given market.

The rules quoted were checked on December 29, 2026. Regulations change more often than kernels: the last two changes that matter here date from May 2025 (EU) and from January 2026 (US). Put a date next to every limit in your own documents, and plan who checks them again.
:::

## A regulatory domain is a list of frequency rules

```text
$ iw reg get                                  (Linux 7.3.8 lab, shortened)
country US: DFS-FCC
	(5250 - 5350 @ 80), (N/A, 24), (0 ms), DFS, AUTO-BW
	[...]
	(5925 - 7125 @ 320), (N/A, 12), (N/A), NO-OUTDOOR, PASSIVE-SCAN
country DE: DFS-ETSI
	(5250 - 5350 @ 80), (N/A, 20), (0 ms), NO-OUTDOOR, DFS, AUTO-BW
	(5945 - 6425 @ 320), (N/A, 23), (N/A), NO-OUTDOOR
```

Range and maximum bandwidth, antenna gain and EIRP, CAC time, flags

::: notes
A rule applies to a frequency range. `map_regdom_flags()` projects it on each channel of each device as `IEEE80211_CHAN_*` flags, and cfg80211 checks them at each request; trace `cfg80211_reg_can_beacon` when an access point (AP) refuses to start. Read a line as: from 5250 to 5350 MHz, at most 80 MHz wide, 24 dBm of equivalent isotropically radiated power (EIRP), no specific channel availability check (CAC) time, and radar detection mandatory.

`AUTO-BW` lets the kernel compute a wider channel across adjacent rules. `PASSIVE-SCAN` is how `iw` prints `NO_IR`, "no initiating radiation": the device may not probe or beacon first, but it may answer an AP that is already there.

Newer flags serve 6 GHz: `NL80211_RRF_PSD` (6.7), `NO_6GHZ_VLP_CLIENT` and `NO_6GHZ_AFC_CLIENT` (6.8, first named `NO_UHB_*`), `ALLOW_6GHZ_VLP_AP` (6.11). The file `regulatory.db` cannot carry them (`enum fwdb_flags` has five values), so they come from drivers.

Domain `00` is the *world* domain. It is not a country: it is a conservative common set, with `NO_IR` on all 5 GHz channels and no 6 GHz at all in this database. A product that stays in `00` works as a station on many channels but cannot run a 5 GHz AP. Check this first when an AP only starts on 2.4 GHz.
:::

## regulatory.db is signed, and the kernel holds the keys

- Files: `regulatory.db` and the detached signature `regulatory.db.p7s`, in the firmware path
- Header: magic `RGDB`, version 20, then countries, collections, rules
- Keys: `net/wireless/certs/`, plus `CONFIG_CFG80211_EXTRA_REGDB_KEYDIR`
- Failure: the static world domain stays in place

```text
cfg80211: loaded regulatory.db is malformed or signature is missing/invalid
cfg80211: failed to load regulatory.db
```

::: notes
The database replaced the CRDA helper. `query_regdb_file()` requests the file asynchronously at the first hint, `valid_regdb()` checks the structure and the signature, and `reg_reload_regdb()` replaces it at run time when user space sends `NL80211_CMD_RELOAD_REGDB` (`iw reg reload`).

`CONFIG_CFG80211_REQUIRE_SIGNED_REGDB` is on by default. It can only be turned off when `CONFIG_CFG80211_CERTIFICATION_ONUS` is set, an option whose help text tells you that compliance becomes your job.

::: embedded
When cfg80211 is built in, the first request may run before the root filesystem is mounted. The load fails and the device stays in domain `00`. Build cfg80211 as a module, embed both files with `CONFIG_EXTRA_FIRMWARE`, or reload later.
:::

The two messages on the slide are the strings of `regdb_fw_cb()`. Test for them in your boot log check. Update the database like any security component: it comes from the `wireless-regdb` project, and your image has a version of it.
:::

## Hints are queued, then judged one at a time

![D32. Regulatory hint processing](../diagrams/D32-regulatory-hint-processing.mmd)

::: notes
Nobody sets the regulatory domain directly. Everyone sends a *hint*: the core at initialization, a user through `NL80211_CMD_REQ_SET_REG`, a driver through `regulatory_hint()`, and mac80211 or a driver when the station has associated with an AP whose beacon carries a country element.

`reg_process_hint()` gives each hint a treatment. An accepted one leads to a database lookup, an intersection if the treatment requires it, then `wiphy_update_regulatory()` for every device, which also calls the driver's `.reg_notifier()`.

Two asynchronous effects surprise people. `iw reg set` returns before the change is effective, so a script must wait for the event (`iw event`) rather than sleep. And interfaces that use a channel that has become illegal are not stopped at once: `REG_ENFORCE_GRACE_MS` gives user space 60 seconds to move them, then `cfg80211_leave_locked()` ends them.

`iw reg set` needs `CAP_NET_ADMIN` in the initial user namespace (`GENL_ADMIN_PERM`). A container with network administration rights in its own user namespace cannot change it.
:::

## Conflicts are intersected: only stricter

| New hint | Current domain set by | Result |
|---|---|---|
| user | core, driver, or user | replaces it |
| user | country element | intersection |
| driver | core | replaces it |
| driver | anything else, other country | intersection for this device |
| country element | anything but a country element | replaces it |
| second card, other country element | country element | ignored |

::: notes
The table summarizes `__reg_process_hint_user()`, `__reg_process_hint_driver()`, and `__reg_process_hint_country_ie()` in Linux 7.3. Cellular base station hints, an option that few systems enable, take precedence over all of them.

`reg_rules_intersect()` is short and worth reading. It keeps the common part of the frequency range, the smaller bandwidth, the smaller EIRP, the longer CAC time, and the union of the flags. An intersected domain shows the country code `98` in `iw reg get`. Seeing `98` in a support log means that two sources disagree.

The country element only has an effect after association. On disconnection, `regulatory_hint_disconnect()` restores the previous settings.

::: security
A country element is unauthenticated in a beacon. A rogue AP can announce another country. The per-device limits set by `REGULATORY_STRICT_REG`, or a self-managed driver, bound the damage. Without them, the announced country replaces the user's setting while the station is associated.
:::
:::

## Many recent devices manage their own rules

- `REGULATORY_WIPHY_SELF_MANAGED`: firmware provides the domain, the driver calls `regulatory_set_wiphy_regd()`
- The device ignores `iw reg set`, country elements, and `regulatory.db`
- In 7.3: `iwlwifi`, `ath11k`, `ath12k`, `mt7921`, `mt7925`, `qtnfmac`
- Weaker variant: `REGULATORY_STRICT_REG`, the driver's domain is an upper bound

```sh
iw reg get          # "phy#0 (self-managed)" comes after "global"
```

::: notes
Firmware enforcement has an obvious advantage for certification: the limits hold even when the host is compromised. It also has a cost, stated in `include/net/regulatory.h`: the use of this flag is "generally discouraged", because two devices of one system can then follow contradictory rules.

For debugging, always read the *phy* section, not the global one. Many forum answers suggest `iw reg set` for a card on which it changes nothing. A user hint is still forwarded to the driver's `reg_notifier`, and some drivers pass it on to the firmware, which decides.

The presence of the flag in a driver's source does not mean that every chip of the family uses it. `mt7921` and `mt7925`, for example, set it from their own `regd.c`, in cases that depend on the platform and the firmware. Check with `iw reg get` on the target.

Self-managed drivers are also the way in which 6 GHz power types and spectral density limits reach cfg80211 today.
:::

## Transmit power is the smallest of several limits

`txpower` = minimum of:

1. regulatory EIRP of the channel, combined with the driver's own limit (`orig_mpwr`)
2. the AP's constraint: country element, power constraint, or 6 GHz transmit power envelope
3. the user's request: `iw dev wlan0 set txpower fixed 1000` (mBm)

Below the host: SAR tables, calibration, thermal limits

::: pitfall
EIRP includes the antenna. A 5 dBi antenna leaves 5 dB less at the connector.
:::

::: notes
`__ieee80211_recalc_txpower()` is almost a transcription of the list: the channel's maximum, then `min()` with `user_power_level`, then with `ap_power_level`. The user can only lower the value.

The firmware then applies what the host does not see. The specific absorption rate (SAR) limits exposure near the body. Two paths exist: tables in the platform firmware (ACPI) or in the device tree and calibration files, and the nl80211 command `NL80211_CMD_SET_SAR_SPECS`, which ends in `.set_sar_specs()` and is implemented by some drivers.

Antenna gain deserves a review on every board. The regulator limits EIRP: conducted power, plus antenna gain, minus cable loss. The firmware can only subtract the gain it knows. A module certified with a 2 dBi antenna and shipped with a 5 dBi one exceeds the limit with perfect software. For spectral density limits, a wider channel allows more total power, until the EIRP limit applies.

The value printed by `iw dev` is a target, not a measurement.
:::

## DFS: listen first, leave fast, stay away

![D33. DFS channel states](../diagrams/D33-dfs-channel-states.mmd)

::: notes
Dynamic frequency selection (DFS) protects radars at 5 GHz. The kernel stores one state per 20 MHz channel, in `enum nl80211_dfs_state`.

A DFS channel starts as *usable*, which means "usable after a check". The daemon starts a CAC with `NL80211_CMD_RADAR_DETECT`. When it ends without a detection, the channel becomes *available*, and the AP may beacon. The driver keeps looking for radar while the AP operates. A detection makes the channel *unavailable* for the non-occupancy period, `IEEE80211_DFS_MIN_NOP_TIME_MS`, 30 minutes. A delayed work, `cfg80211_dfs_channels_update_work()`, brings it back to usable.

The validity of a CAC depends on the region. In the ETSI region, `regulatory_pre_cac_allowed()` returns true and a completed check stays valid. Elsewhere it expires two seconds after the channel is no longer in use (`REG_PRE_CAC_EXPIRY_GRACE_MS`).

`regulatory_propagate_dfs_state()` shares states between devices of the same DFS region, so a second radio benefits from the first one's detection.
:::

## Division of labor when a radar appears

| Step | Who | Limit (FCC §15.407(h)) |
|---|---|---|
| Recognize the pulses | hardware and driver | -62 or -64 dBm threshold |
| Mark the channel, notify | cfg80211, `cfg80211_radar_event()` | |
| Choose a new channel, announce it (CSA) | hostapd, `hostapd_dfs_radar_detected()` | 200 ms of traffic |
| Leave | mac80211, driver | 10 s in total |
| Avoid the channel | cfg80211 timer | 30 min |

`enable_background_radar=1` checks the next channel in advance, on a spare chain

::: notes
The channel switch announcement (CSA) must reach clients before the AP leaves. Within the ten seconds, normal traffic may last 200 ms at most; the rest is for brief control and management frames. The EU limits are set through EN 301 893, which the EU decision on 5 GHz (Implementing Decision (EU) 2022/2307) uses as the reference for efficient protection.

*Background CAC* removes the one-minute silence. With `NL80211_EXT_FEATURE_RADAR_BACKGROUND`, a dedicated receive chain checks another channel during normal operation. In 7.3 the callback `set_radar_background` exists in `mt7915`, `mt7996`, and `mac80211_hwsim`.

::: pitfall
EN 301 893 (V2.1.1) requires a longer check, 10 minutes, for channels that overlap 5600 to 5650 MHz (weather radars). The lab database shows `0 ms` for that range in `DE`, and the kernel then uses its default of 60 s. hostapd takes the value from the kernel. Verify the real CAC duration on your product with a clock and a second radio.
:::

A station needs no CAC, because it transmits under the control of the AP. It must still obey the switch.
:::

## 6 GHz: the type of AP sets the power

| Type in the 6 GHz operation element | cfg80211 | Client needs |
|---|---|---|
| Low power indoor (LPI) | `IEEE80211_REG_LPI_AP` | nothing special |
| Standard power (SP) | `IEEE80211_REG_SP_AP` | `NO_6GHZ_AFC_CLIENT` not set |
| Very low power (VLP) | `IEEE80211_REG_VLP_AP` | `NO_6GHZ_VLP_CLIENT` not set |

- mac80211 stores it in `bss_conf->power_type` and applies the transmit power envelope
- Scan results show a mismatch as `CANNOT_USE_6GHZ_PWR_MISMATCH`

::: notes
At 5 GHz one table of limits is enough. At 6 GHz the same channel has several limits, depending on the kind of AP. The AP states its type in the HE Operation element, and the client must adapt its own power.

`cfg80211_get_6ghz_power_type()` parses the field, and `cfg80211_6ghz_power_type_valid()` compares it with the channel flags. If the client is not approved for that type, the BSS stays visible in scan results with `use_for` equal to zero. A user then sees the network but cannot join it, and the reason is only in the nl80211 attribute. Print it in your support tools.

In hostapd, `he_6ghz_reg_pwr_type` sets the advertised type: 0 for indoor, 1 for standard power, 2 for very low power, with further values for combined types. The setting is a declaration to clients. It does not limit the radio and does not make a device legal, so derive it from the approval of the product, never from a user menu.

There is no legacy traffic at 6 GHz, and a client may not probe freely. Discovery uses the 5 GHz neighbor report, FILS discovery frames, or preferred scanning channels.
:::

## Same band, different rules

| | EU and France | US |
|---|---|---|
| Band | 5945-6425 MHz | 5925-7125 MHz |
| LPI access point | 23 dBm, 10 dBm/MHz | 30 dBm, 5 dBm/MHz |
| LPI client | same as the AP | 24 dBm, -1 dBm/MHz |
| Standard power | not provided for | 36 dBm, 23 dBm/MHz, with AFC |
| VLP | 14 dBm, 1 dBm/MHz | 14 dBm, -5 dBm/MHz |
| Geofenced variable power | not provided for | 24 dBm, 11 dBm/MHz |

EIRP limits, checked December 29, 2026

::: notes
**EU**: Implementing Decision (EU) 2021/1067, with the annex replaced by Implementing Decision (EU) 2025/913 of May 20, 2025. LPI is for indoor use, including aircraft and trains with metal-coated windows, not road vehicles; the AP has an integrated antenna, wired power, and no battery. VLP is a portable device, indoors or outdoors, not on drones. Its emissions below 5935 MHz are limited to -37 dBm/MHz if it first tries channels above 6105 MHz, else -45 dBm/MHz. Harmonized standard: EN 303 687 V1.1.1, cited with restrictions by Implementing Decision (EU) 2025/893.

**France**: Arcep decision 2021-2184 of October 14, 2021, approved by the order of November 12, 2021. Arcep consulted until October 28, 2025 on an amendment that transposes 2025/913. We did not find the final text: check Légifrance.

**US**: 47 CFR §15.407. Standard power and geofenced variable power (GVP) cover 5925-6425 and 6525-6875 MHz only. GVP comes from the Fourth Report and Order, FCC 26-1, in effect since April 27, 2026.

**Consequence**: one image, but per-market channels, power types, antennas, and labels. The band 6425-7125 MHz has no harmonized Wi-Fi rule in the EU; the draft CEPT Report 94 (June 2026) gives priority to mobile networks above 6585 MHz.
:::

## Standard power needs permission from a server

- **AFC**: the AP sends its position and uncertainty; the system returns channels and power
- FCC rule: contact at least once per day; without it, stop at 11:59 p.m. the next day
- hostapd 2.12: `CONFIG_AFC=y`, `he_6ghz_reg_pwr_type=1`, `afcd_sock=...`
- hostapd builds the request and applies the answer; **you** supply the AFC daemon

::: security
47 CFR §15.407(k)(8)(v) requires protection against unapproved AFC systems, tampering, and interception.
:::

::: notes
Automated frequency coordination (AFC) protects fixed microwave links. The device must determine its position automatically, with a 95% confidence uncertainty, and report its FCC identifier and serial number (§15.407(k)(8) and (9)).

In hostapd, `src/ap/afc.c` writes a JSON request to a UNIX socket, reads the response, disables the channels that are not granted, and restarts channel selection if necessary. It schedules the next request at 80% of the remaining validity, and retries after 180 seconds on failure. The other end of the socket, `afcd`, is not in the hostapd tarball: it carries the HTTPS session, the provider's credentials, and the certificate checks.

Two points for a design review. First, the position parameters are plain lines in `hostapd.conf`. The rule asks for automatic geolocation, so generate them from a trusted source and protect the file. Second, look at what happens when the server is unreachable. Test the shutdown rule, because the kernel knows nothing about AFC and will not enforce it.

The EU decision has no standard power category, so do not enable this path there.
:::

## A country menu can break the approval of the product

| Rule | Text, paraphrased |
|---|---|
| EU 2022/2307, annex, DFS | no user access to settings that break DFS compliance, including the country and the band; no software that breaks it |
| FCC §15.407(i)(1) | third parties cannot reprogram the radio outside its certified parameters |
| FCC §15.407(i)(2) | the operator cannot disable DFS |

Product consequence: the country is **provisioned**, signed, and not a user preference

::: notes
On a development board, `iw reg set` is a convenience. On a product, it is a way to leave the approved configuration. The EU decision names the case explicitly for the DFS bands: it covers changing the country of operation if the equipment then no longer meets the DFS requirements.

A design that answers the rules:

1. Store the market in signed or write-once data at production. Offer in the interface only the countries of that market, or none.
2. Set the domain from this data at boot, before any daemon. Give `CAP_NET_ADMIN` to the network service only.
3. Prefer firmware limits: a self-managed domain, or `REGULATORY_STRICT_REG`.
4. Keep `CONFIG_CFG80211_REQUIRE_SIGNED_REGDB=y`, no `CONFIG_CFG80211_CERTIFICATION_ONUS`, and only your needed keys.
5. Use secure boot and signed modules, otherwise the previous points can be patched out.
6. Test in CI that a change of country by an unprivileged user fails, and that a rogue country element does not widen the limits.

Open-source obligations still apply. Restricting radio parameters does not require locking the whole system, and the partition of the two deserves an early discussion with your legal team.
:::

## Source walk: reg.c, mlme.c, dfs.c

| Read | Question to answer |
|---|---|
| `valid_regdb()`, `net/wireless/reg.c` | What is checked before the signature? |
| `__reg_process_hint_user()` | When is a user hint ignored? |
| `reg_rules_intersect()` | Which fields use `min()`, which use `max()`? |
| `reg_wdev_chan_valid()` | Which interface types are never stopped? |
| `cfg80211_dfs_channels_update_work()` | Who is told that the period ended? |
| `hostapd_dfs_radar_detected()` | What if no channel is free? |

::: notes
Allow fifteen minutes. The first four functions are in one file of about 4400 lines, so search by name.

`Documentation/networking/regulatory.rst` gives the history and the driver interface. Read it with care, because parts of it still describe CRDA.

For the 6 GHz client side, `cfg80211_6ghz_power_type()` in `include/net/cfg80211.h` is a short inline function. Notice the case of an indoor standard power AP: the result depends on the client's flags, since a client without permission for standard power may still treat the AP as LPI.

Between 6.1 and 7.3, the main differences are the 6 GHz flags, the per-link CAC state needed for Multi-Link Operation, and the replacement of the regulatory platform device by a faux device.
:::

## Common mistakes

- Running an AP product in the world domain `00`
- Reading the global domain when the device is self-managed
- Ignoring the antenna gain in the power budget
- Starting an AP on a DFS channel without explaining the minute of silence to the user
- Copying US 6 GHz limits to an EU product
- Shipping `iw` with a writable country setting

::: notes
The fourth mistake generates support calls: after a power cut, the AP is silent for at least the CAC duration, and the customer resets it, which starts the check again. Show the state on a LED or in the application, start on a non-DFS channel, or use background CAC.

The fifth comes from datasheets. A chip "supports 1200 MHz of 6 GHz spectrum" in the US, but only 480 MHz in the EU, so it has room for one 320 MHz channel without overlap instead of three.

Lab L13 follows this slide (20 minutes). It changes the regulatory domain in the simulated testbed, starts an AP on a DFS channel, and triggers `dfs_simulate_radar` in the debugfs directory of `mac80211_hwsim`. You then watch the announcement, the channel change, and the state `unavailable`.
:::

## Summary and review questions

Hints may only make rules stricter, unless they come first; the product must fix the first one.

1. What does country `98` mean in `iw reg get`?
2. What happens if `regulatory.db` has a bad signature?
3. Which component chooses the new channel after a radar event?
4. Why does `iw reg set` have no effect on some cards?
5. Which EU rule covers user access to the country setting?
6. Why can a 6 GHz network be visible and impossible to join?

::: notes
**Answers**

1. The domain is the intersection of two others. Two sources disagree.
2. The kernel rejects it, logs a message, and keeps the built-in world domain, so most 5 GHz channels cannot be used for an AP.
3. hostapd, or firmware with DFS offload. The kernel marks the channel, sends the event, and counts the 30 minutes.
4. The device is self-managed: its domain comes from firmware.
5. Implementing Decision (EU) 2022/2307, in the annex, for the bands subject to DFS. In the US, 47 CFR §15.407(i) has a similar purpose.
6. The client is not approved for the type of AP (standard power or very low power). cfg80211 keeps the BSS in the list but marks it as unusable, with a power mismatch reason.
:::
