---
module: 1
title: Stack overview and history
part: I
minutes: 60
slides: 15
labs: L01
kernel: 7.3
---

## Which component owns which decision? {.talk}

After this module you can:

- place every Wi-Fi component on one diagram, with the interface between each pair
- say where the MLME runs on a given device, and what follows for debugging
- explain why `iw` replaced `iwconfig`
- find the source file and the mailing list for a given behavior

::: notes
Most Wi-Fi investigations start with the wrong component. Someone reads driver code for a week, and the decision was made by the supplicant, or by a firmware that no source describes. This module gives the map that avoids it.

The recurring question of the course is on the title of this slide. For each behavior you observe, such as a roam, a rate change, a dropped frame, or a missing channel, ask who decided. The answer is a component, that component has an interface, and that interface can be traced.

One term is needed immediately. The *MLME* (MAC sublayer management entity) is the part of the standard that scans, authenticates, associates, and leaves. Where the MLME runs is the main difference between Wi-Fi drivers.

The reference kernel is Linux 7.3. Callouts mention what differs on Linux 6.1, the oldest kernel covered.
:::

## Eight actors, four boundaries {.talk}

![D01. Layered architecture: control on top, data below, one radio at the end](../diagrams/D01-layered-architecture.mmd)

::: notes
Read the diagram from left to right. Each arrow is an interface with a name, and each name can be traced.

- *Network manager to supplicant*: D-Bus. Policy such as "which network do I prefer" lives here.
- *Supplicant to kernel*: nl80211, a generic netlink family. It is *stable UAPI*, defined in `include/uapi/linux/nl80211.h`.
- *cfg80211 to its driver*: `struct cfg80211_ops`, an *in-kernel API*. mac80211 is one implementation of it, and each FullMAC driver is another.
- *mac80211 to its driver*: `struct ieee80211_ops`, also in-kernel API.

Data takes a different route. An application writes to a socket, the TCP/IP stack calls `ndo_start_xmit`, and the frame reaches mac80211 or a FullMAC driver directly. cfg80211 never sees it.

Two actors are easy to forget. The firmware is a second operating system with its own bugs and its own release cycle. The air is shared with devices you do not control.
:::

## Three planes share one radio

| Plane | Carries | Entry point | Typical failure |
|---|---|---|---|
| Control | requests and events between daemons and kernel | nl80211 | command rejected, event missed |
| Management | 802.11 frames that build the link | MLME, `NL80211_CMD_FRAME` | timeout, status code |
| Data | user packets | `ndo_start_xmit`, NAPI | loss, latency, low rate |

All three end in the same transmit queues and compete for the same airtime

::: notes
Networking engineers know the control and data planes. Wi-Fi adds a third one between them. Management frames, such as beacons, authentication, association, and action frames, are neither host-local messages nor user traffic. They travel on the air, and a peer that you do not control answers them.

The distinction guides the choice of tool:

- control plane: `iw event`, or a capture of netlink itself with nlmon (Module 4)
- management plane: a monitor interface
- data plane: counters and traces, since a capture on `wlan0` shows only Ethernet frames

The planes are not independent. EAPOL frames look like data on the air but serve key management. The kernel therefore treats them specially, as the *control port*. A saturated data plane can also delay management frames enough to break an association. "The association failed" may then be a data plane problem.
:::

## The location of the MLME splits drivers in two {.talk}

![D02. SoftMAC and FullMAC: the same request, two owners of the MLME](../diagrams/D02-fullmac-softmac.dot)

::: notes
In a *SoftMAC* design, mac80211 runs the MLME on the host. The driver moves 802.11 frames and programs the hardware. The device keeps only what needs microsecond timing: acknowledgment, backoff, and retry.

In a *FullMAC* design, the firmware runs the MLME. The driver translates a cfg80211 request into vendor commands and exchanges Ethernet frames.

The source tells you which one you have. A driver that calls `ieee80211_alloc_hw()` uses mac80211. A driver that calls `wiphy_new()` itself registers directly with cfg80211. In Linux 7.3 that second group contains ath6kl, wil6210, brcmfmac, libertas, mwifiex, wilc1000, nxpwifi, and qtnfmac.

The border is not sharp. nxpwifi implements `.auth` and `.assoc` without mac80211, and mwifiex can do the same on some chips (its `host_mlme` flag). In the other direction, recent SoftMAC devices such as iwlwifi or ath12k move rate control, aggregation, and scanning into firmware. Treat the two names as the ends of a scale.
:::

## SoftMAC and FullMAC fail differently {.talk}

| Question | SoftMAC | FullMAC |
|---|---|---|
| Who builds the association request? | mac80211 | firmware |
| Can a kernel patch fix an MLME bug? | yes | no, only the vendor |
| Does `mlme.c` tracing help? | yes | no |
| Is a monitor mode useful? | usually | often limited or absent |
| Who decides to roam? | supplicant | firmware, often |
| New security feature | kernel and supplicant update | needs new firmware |

::: embedded
Ask the module vendor for the firmware update policy before you choose a FullMAC part. A protocol flaw cannot be fixed from your kernel tree.
:::

::: notes
The table is a purchasing guide as much as a debugging guide.

FullMAC saves host CPU and power. The host can sleep while the firmware keeps the association, answers ARP, and roams. That is why phones and small SoCs use it. The price is dependence: when the 2017 to 2021 waves of protocol vulnerabilities appeared, SoftMAC users received most fixes through kernel updates, while FullMAC users waited for a vendor binary.

SoftMAC gives visibility. Every management frame passes through `net/mac80211/mlme.c`, which has tracepoints, debug messages, and readable source.

To classify a device on a running system, look for the directory `/sys/kernel/debug/ieee80211/phy0/`. mac80211 fills it with entries such as `hwflags` and `aqm` (*debug only*). `iw phy` helps too: its list of supported commands contains `authenticate` and `associate`, or `connect`. Lab L01 does this exercise.
:::

## Twenty years of APIs still overlap {.talk}

![I01. Timeline of the Linux wireless stack](../illustrations/I01-stack-timeline.svg)

::: notes
Three phases explain most of the vocabulary found in old documentation.

*The ioctl era.* Wireless Extensions (WEXT) date from 1996 and 1997. They added a set of ioctls to a network device: a channel, an ESSID, a key. Each driver implemented its own MLME.

*The softmac forks.* A shared 802.11 library appeared in 2.6.14, extracted from the Intel ipw drivers, and a softmac layer in 2.6.17. At the same time Devicescape released a complete 802.11 stack. The copyright header of `net/mac80211/main.c` still names Instant802 and Devicescape. That stack became mac80211 and was merged in 2.6.22; the softmac layer was gone in 2.6.26.

*The current model.* cfg80211 separates configuration from implementation, and nl80211 carries it over netlink, with events and extensible attributes.

The versions on the timeline are the first release tags that contain the corresponding file or symbol, which you can check with `git tag --contains`. Dates of merges into development trees are earlier.
:::

## cfg80211 answers iwconfig, except on Wi-Fi 7

```c
/* net/wireless/wext-core.c, get_handler(), Linux 7.3 */
#ifdef CONFIG_CFG80211_WEXT
	if (dev->ieee80211_ptr && dev->ieee80211_ptr->wiphy) {
		wireless_warn_cfg80211_wext();
		if (dev->ieee80211_ptr->wiphy->flags & WIPHY_FLAG_SUPPORTS_MLO)
			return NULL;
		handlers = dev->ieee80211_ptr->wiphy->wext;
	}
#endif
```

- `CONFIG_CFG80211_WEXT` builds a translation layer, `wext-compat.c`
- A device with Multi-Link Operation (MLO) gets no handler: the ioctl fails

::: older
The refusal and its warning appeared in Linux 6.3. Linux 6.1 has neither.
:::

::: notes
WEXT is not removed. It is an emulation on top of cfg80211, and Kconfig describes it as an option for old user space.

`wireless_warn_cfg80211_wext()` prints "uses wireless extensions which will stop working for Wi-Fi 7 hardware; use nl80211" with the name of the process. It uses `pr_warn_once()`, so only the first offender after boot is named. Other programs may use the interface silently. To find them all, trace the ioctl instead of reading the log.

The limitation has a technical cause. WEXT describes one interface with one channel, one BSSID, and one rate. An MLO connection has several of each, and there is no correct single answer.

A few very old drivers, such as those in `ipw2x00`, implement WEXT natively and select `CONFIG_WIRELESS_EXT`. They are the only remaining reason to see that symbol.
:::

## A new product should not ship iwconfig

| Old command | Replacement | What WEXT cannot express |
|---|---|---|
| `iwconfig wlan0` | `iw dev wlan0 link`, `info` | width, MCS, links |
| `iwlist wlan0 scan` | `iw dev wlan0 scan` | most elements, 6 GHz data |
| `iwlist wlan0 channel` | `iw phy phy0 channels` | DFS state, power limits |
| `iwconfig wlan0 essid X` | `wpa_supplicant`, `iwd` | RSN, SAE, PMF |
| `iwevent` | `iw event -t` | reason and status codes |
| `/proc/net/wireless` | `iw dev wlan0 station dump` | per-station counters |

::: notes
Two arguments convince a product team.

*It fails silently.* The interface name appears in `iwconfig` with "no wireless extensions" on a Wi-Fi 7 device, and a script that parses this output concludes that there is no Wi-Fi.

*It loses information.* The lab output in `results/tools-70-legacy-wext.txt` shows `iwlist` printing most elements of a beacon as `IE: Unknown`. The same beacon is fully decoded by `iw`.

Programs should not parse `iw` output either. Its authors state that the format is not stable. Use the netlink interface, through libnl, pyroute2, or a generated client, as in Module 6. In a product with NetworkManager or iwd, use their D-Bus API.

::: security
Disable `CONFIG_CFG80211_WEXT` when nothing needs it. It removes an ioctl parser that unprivileged processes can partly reach.
:::
:::

## The source tree follows the layers

| Path | Content |
|---|---|
| `include/uapi/linux/nl80211.h` | commands and attributes, *stable UAPI* |
| `net/wireless/` | cfg80211: `nl80211.c`, `scan.c`, `sme.c`, `reg.c`, `chan.c` |
| `net/mac80211/` | SoftMAC core: `mlme.c`, `tx.c`, `rx.c`, `sta_info.c`, `key.c` |
| `include/net/cfg80211.h`, `mac80211.h` | in-kernel APIs, with documentation |
| `include/linux/ieee80211*.h` | frame formats and constants of the standard |
| `drivers/net/wireless/` | drivers, by chip vendor |
| `drivers/net/wireless/virtual/` | `mac80211_hwsim`, `virt_wifi` |

::: notes
The layout is regular enough that you can guess most locations. A question about a command starts in `net/wireless/nl80211.c`, at the `nl80211_*` handler. A question about a management frame starts in `net/mac80211/mlme.c` for a station, or in hostapd for an access point. A question about the contents of a frame starts in `include/linux/ieee80211.h`.

Sizes give an idea of where complexity lives. In Linux 7.3, `nl80211.c` has about 23,700 lines and `mlme.c` about 12,000. No one reads them from top to bottom. Search for a command, a callback, or a message seen in `dmesg`, then follow the calls.

The two headers `cfg80211.h` and `mac80211.h` contain the best documentation available, as kernel-doc comments. They are also rendered in `Documentation/driver-api/80211/`.

Since Linux 6.19, the frame format header is split by generation, for example `ieee80211-eht.h` and `ieee80211-uhr.h`. Search the group with a wildcard.
:::

## Patches go through wireless-next, not net-next

- **wireless**: fixes for the current release
- **wireless-next**: new features for the next one
- Both feed the networking trees (`net`, `net-next`), then mainline
- List: `linux-wireless@vger.kernel.org`; queue: Patchwork
- Some drivers have their own tree first, such as ath or mt76
- Subject prefix: `[PATCH wireless]` or `[PATCH wireless-next]`

::: notes
The `MAINTAINERS` file names these trees in the entries "802.11 (including CFG80211/NL80211)", "MAC80211", and "NETWORKING DRIVERS (WIRELESS)". Run `scripts/get_maintainer.pl` on your patch instead of guessing.

Knowing the path has practical value even if you never send a patch:

- To know whether a bug is fixed, search the linux-wireless archive and the `wireless` tree before mainline. A fix can be public for weeks before it reaches a stable release.
- To evaluate a feature, look at `wireless-next`. It shows what the next kernel will contain.
- To judge a vendor driver, check whether its authors post on this list.

A new nl80211 command or cfg80211 callback needs an in-tree user. An interface added only for an out-of-tree driver is refused. Module 24 describes the submission process in detail.
:::

## A dead radio is often another subsystem's fault

| Subsystem | Role for Wi-Fi | Symptom when it fails |
|---|---|---|
| rfkill | blocks the radio, by software or GPIO | interface up refused, "RF-kill" |
| Firmware loader | loads firmware and `regulatory.db` | probe fails, few channels |
| Crypto | software ciphers, database signature | association stops at the key |
| MMC/SDIO, USB, PCI | transport and enumeration | no `phy` at all |
| MHI, QRTR, QMI | host link of Qualcomm devices | firmware never ready |
| Power sequencing | rails and enable lines | device absent from the bus |
| LEDs, thermal | activity LED, throttling | throughput falls when hot |

::: notes
In embedded work, many "the Wi-Fi does not work" reports end in one of these lines. The wireless code has not even started.

Check them in order of appearance in the boot log: power, bus, firmware, regulatory, then Wi-Fi itself.

Some links are visible in Kconfig. cfg80211 selects `FW_LOADER`, because it loads the regulatory database as a firmware file, and depends on `RFKILL || !RFKILL`, which prevents a built-in cfg80211 with a modular rfkill. ath12k selects `MHI_BUS`, `QRTR`, and `QRTR_MHI`, and `PCI_PWRCTRL_PWRSEQ` where available. If you trim a configuration by hand, these are the options you lose.

Thermal support is per driver. ath10k, ath11k, ath12k, iwlwifi, and some mt76 devices register a cooling device or a thermal zone. Under heat the firmware reduces its duty cycle, and the throughput graph falls in steps. Module 23 returns to power sequencing and firmware packaging.
:::

## From symptom to owner in one table {.talk}

| Symptom | First suspect | First evidence |
|---|---|---|
| Network not listed | regulatory, or scan | `iw reg get`, `iw phy` |
| Wrong AP chosen | supplicant | its debug log |
| Association refused | AP policy | status code in a capture |
| Key exchange timeout | credentials, or lost EAPOL | capture, `iw event -t` |
| Low rate | rate control or signal | `iw station dump` |
| Unexplained roam | supplicant or firmware | who sent the event first |
| Interface disappears | bus, power, firmware crash | `dmesg` |

::: notes
This table is the summary of the module, and the opening move of every later one. It names a *first* suspect only, and the evidence may point elsewhere.

"Who sent the event first" deserves an explanation. With `iw event -t`, a roam decided by the supplicant shows an authentication or connect request before the change. A roam decided by a FullMAC firmware appears as a bare roam notification, `NL80211_CMD_ROAM`, because `cfg80211_roamed()` reports a fact that has already happened.

Ask participants for a recent incident from their own work, and place it in the table. The exercise takes five minutes and usually shows that the first suspect at the time was the driver, whatever the symptom.
:::

## Source walk: from command to frame

| Read | Question to answer |
|---|---|
| `nl80211_authenticate()` in `nl80211.c` | What is validated before the driver is called? |
| `mac80211_config_ops` in `net/mac80211/cfg.c` | Which callbacks does mac80211 provide? |
| `ieee80211_mgd_auth()` in `mlme.c` | Where is the station entry created? |
| `brcmf_cfg80211_connect()` in brcmfmac | What replaces these steps in a FullMAC driver? |
| `get_handler()` in `wext-core.c` | When does `iwconfig` get no answer? |

::: notes
Allow ten minutes. The goal is orientation, not detail: open each function, answer the question in one sentence, and move on. Modules 5 to 7 come back to all of them.

`mac80211_config_ops` is the hinge of the whole architecture. It is a `struct cfg80211_ops` like that of any FullMAC driver, which shows that, for cfg80211, mac80211 is only one more driver.

In `brcmf_cfg80211_connect()`, look for what is missing. No frame is built. The function converts parameters into firmware variables, then issues a join command. Everything that follows happens inside the chip and comes back as an event.
:::

## Common mistakes

- Reading `mlme.c` to debug a FullMAC device
- Concluding "no Wi-Fi" from the output of `iwconfig`
- Parsing the text output of `iw` in a product
- Updating the kernel and keeping a five-year-old firmware
- Building cfg80211 into the kernel without the regulatory database in the initramfs
- Calling every failure a driver bug

::: notes
The fifth mistake is specific to embedded images. When cfg80211 is built in, it requests `regulatory.db` before the root file system is mounted. The request fails, and the device stays on the restrictive world domain, with fewer channels and no transmission on some of them. Build cfg80211 as a module, or include the database and its signature `regulatory.db.p7s` in the initramfs or in `CONFIG_EXTRA_FIRMWARE`. Module 14 covers the details.

Lab L01 follows this slide (20 minutes). Participants identify the phy, driver, bus, firmware, and daemon of a running system, and fill in a table. If they have a laptop with Wi-Fi, they should repeat it there: the simulated radio has no bus and no firmware, and the comparison makes both visible.
:::

## Summary and review questions

Policy lives in user space, configuration in cfg80211, and the MLME in mac80211 or in firmware.

1. Which interface separates mac80211 from cfg80211?
2. How can you tell a FullMAC driver from its source?
3. Name one bug that cannot be fixed on the host of a FullMAC device.
4. Why does WEXT refuse MLO devices?
5. Which subsystem supplies `regulatory.db`?
6. Where should you look for a fix that is not yet in mainline?

::: notes
**Answers**

1. `struct cfg80211_ops`. mac80211 implements it in `net/mac80211/cfg.c`, as a FullMAC driver does in its own file.
2. It calls `wiphy_new()` and fills a `struct cfg80211_ops`, instead of calling `ieee80211_alloc_hw()` and filling a `struct ieee80211_ops`.
3. Any MLME or frame parsing flaw, for example a fragment reassembly bug, since that code runs in firmware.
4. Its data model has one channel, one BSSID, and one rate for each interface. An MLO connection has one of each per link.
5. The firmware loader. cfg80211 asks for it with `request_firmware_nowait()`.
6. In the `wireless` tree and the linux-wireless archive.
:::
