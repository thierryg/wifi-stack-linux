---
module: 16
title: Driver architecture and firmware
part: IV
minutes: 75
slides: 20
labs: -
kernel: 7.3
---

## What should you know before choosing a Wi-Fi chip?

After this module you can:

- map any driver to the same three parts: bus, command layer, data path
- read a driver tree and say which modes and links a chip really supports
- list every file a radio needs from the file system, and who picks it
- describe a firmware crash, its dump, and its recovery
- defend a chip choice for a product that lives ten years

::: notes
A Wi-Fi chip is a small computer running software that you cannot read, connected to a kernel driver that you can. The driver tree is therefore the best public documentation of the chip. This module teaches how to read it, and what to conclude before you sign a purchase order.

Everything said about a specific driver was read in the Linux 7.3 and 7.4 trees, mostly under `drivers/net/wireless/`, and in `MAINTAINERS`. Repeat that reading for your own candidate, since these facts change with each release.

Module 17 goes the other way: it builds two small drivers, without firmware, so that the parts described here are easier to recognize.
:::

## Every driver has the same three parts

![D36. Components of a generic PCIe SoftMAC driver](../diagrams/D36-pcie-softmac-driver.dot)

::: notes
Once you have read one driver, the others look familiar. The control part implements `struct ieee80211_ops` and turns each callback into firmware commands. The data path fills transmit descriptors and polls receive rings. The bus glue probes the device, sets up interrupts, loads the firmware, and resets everything after a crash.

In ath12k, these are `mac.c`, `wmi.c`, `dp_tx.c` and `dp_rx.c`, then `pci.c` and `mhi.c`. In mt76, `main.c` and `mcu.c` in each chip folder, then the shared `dma.c` and `mcu.c` one level up.

A FullMAC driver has the same structure with a different upper edge. It implements `struct cfg80211_ops` and its own `net_device`, receives Ethernet frames, and leaves the 802.11 state machines to firmware. brcmfmac keeps them in `cfg80211.c`, `fwil.c` for commands, and `fweh.c` for events.

Notice the direction of the arrows. Commands and data travel on separate paths, so a device may still pass data while its command path is stuck. When every `iw` command times out but `ping` still works, look there.
:::

## A few families cover most products

| Driver | Generation | Model | Bus |
|---|---|---|---|
| iwlwifi | Wi-Fi 4 to 7 | SoftMAC | PCIe |
| ath9k | Wi-Fi 4 | SoftMAC, no firmware on PCI | PCI, AHB; USB (ath9k_htc) |
| ath10k, ath11k, ath12k | Wi-Fi 5, 6, 7 | SoftMAC | PCIe, AHB; ath10k also SDIO, SNOC |
| mt76 | Wi-Fi 4 to 7 | SoftMAC | PCIe, USB, SDIO, SoC |
| rtw88, rtw89 | Wi-Fi 4 and 5; 6 and 7 | SoftMAC | PCIe, USB; rtw88 also SDIO |
| brcmfmac | Wi-Fi 4 and 5 | FullMAC | SDIO, PCIe, USB |
| mwifiex, nxpwifi | Wi-Fi 4 and 5 | FullMAC | SDIO; mwifiex also PCIe, USB |

::: notes
Read this table as a map. The bus column merges all chips of a family: one chip normally supports one or two of them. Check the `Kconfig` entry of the exact part.

SoftMAC does not mean "no firmware". Apart from ath9k on PCI, every SoftMAC device here runs firmware that schedules frames, builds aggregates, and often controls the rate. The word only says where the management state machines run (MLME, Module 1).

Two consequences for a product. With a SoftMAC chip, a bug in association or roaming can be fixed in the kernel or in wpa_supplicant, by you. With a FullMAC chip, it needs a new firmware from the vendor. In exchange, FullMAC hides most of the work from a small host CPU, and can roam or keep a link alive while the host sleeps.

The generation is what the *driver* announces to cfg80211. A brcmfmac chip sold as Wi-Fi 6 is not announced as such, because the 7.3 code never fills in HE capabilities.

nxpwifi, for the IW61x SDIO parts, is present in 7.3. Its `Kconfig` help mentions only 802.11n/ac, although the driver has an `11ax.c` file: read the code, and ask the vendor.
:::

## Modes, MLO, and maintenance differ most

| Driver | MLO declared for | AP mode | `MAINTAINERS` status |
|---|---|---|---|
| iwlwifi (`mld`) | station | yes | Supported (vendor) |
| ath12k | station and AP | yes, and mesh on AP chips | Supported (vendor) |
| mt76: mt7925 | station | yes | Maintained |
| mt76: mt7996 | station and AP | yes | Maintained |
| rtw89: 8922a, 8922d | station | yes | Maintained (vendor) |
| brcmfmac | no | yes | Supported (vendor) |
| mwifiex | no | yes | Odd Fixes |

::: notes
How the MLO column was established, so that you can repeat it: search for `WIPHY_FLAG_SUPPORTS_MLO`, then read the condition around it, then look at which interface types appear in the driver's `struct wiphy_iftype_ext_capab` table. All seven files that contain the flag are the same in 7.3 and 7.4; one of them is `mac80211_hwsim`, another the older `mvm` part of iwlwifi.

The flag is nearly always conditional. iwlwifi requires an 802.11be SKU and refuses in FIPS mode. mt7925 tests `MT792x_CHIP_CAP_MLO_EN`. ath12k tests `mlo_capable` for the device group. rtw89 tests the chip's `support_link_num`, which is 0 for the Wi-Fi 6 parts, and also a firmware feature. "Wi-Fi 7" on the box is a certification of a product, not a promise about this driver.

The status word comes from the `S:` line. *Supported* means that someone is paid to look after it; *Maintained* that someone does; *Odd Fixes* that there is no time for more than that. The firmware license is the same for all: redistributable binary, no source, according to the `WHENCE` file of linux-firmware. The exceptions are the open firmware for `ath9k_htc`, and the GPLv2 board NVRAM text files in the brcmfmac entry.
:::

## PCIe: shared rings, a doorbell, and many vectors

```c
/* drivers/net/wireless/mediatek/mt76/dma.c, Linux 7.3 */
static void
mt76_dma_kick_queue(struct mt76_dev *dev, struct mt76_queue *q)
{
	wmb();
	if (mt76_queue_is_emi(q))
		*q->emi_cpu_idx = cpu_to_le16(q->head);
	else
		Q_WRITE(q, cpu_idx, q->head);
}
```

- Descriptors live in host memory; the device fetches them by DMA
- `wmb()` makes them visible before the index that announces them
- MSI vectors separate control, copy engines, and data path

::: notes
`mt76_dma_add_buf()` writes one `struct mt76_desc` per pair of buffers: two addresses, a control word, an information word. The function on the slide then publishes the new producer index. Without the barrier, a weakly ordered CPU such as an Arm core could let the device see the index before the descriptor. The bug appears once a week, on one board type. If you write such code, test it on Arm, not only on x86.

ath12k shows how vectors are shared out. Its Wi-Fi 7 configuration asks for 16: three for MHI, which is the boot and control transport, five for the copy engines that carry commands, and eight for the data path. If the platform cannot supply them, `ath12k_pci_msi_alloc()` falls back to a single vector for all.

::: embedded
Many SoC PCIe controllers offer few MSI vectors, or deliver all of them on one interrupt line to one CPU. Check `/proc/interrupts` under load early in the project: this limit cannot be fixed in the driver.
:::
:::

## SDIO and USB replace memory access by requests

| | SDIO | USB |
|---|---|---|
| Transfer | `sdio_readsb()`, `sdio_writesb()` | URB, `usb_submit_urb()` |
| Who initiates | host, always | host, always |
| Interrupt | `sdio_claim_irq()`, or a GPIO | completion of a pending URB |
| Unit | blocks, often 512 bytes | bulk packets |
| Concurrency | one transfer at a time | many queued URBs |
| Main cost | bus lock, sleeping context | host controller, CPU |

::: notes
On these buses the device cannot write into host memory. The driver has to ask, and it does so from a context that can sleep. SDIO work therefore runs in a kernel thread or a work item, and small frames are expensive. Drivers compensate by packing several frames into one transfer. Throughput tuning on SDIO is mostly about aggregation at bus level and bus clock, not about Wi-Fi.

`sdio_claim_host()` locks the whole controller. If the same controller also serves a memory card, both compete.

An SDIO card can signal an interrupt in band, on a data line, but some hosts lose that ability in low power. brcmfmac supports an out-of-band line instead. The device tree must name it `host-wake`, as `brcm,bcm4329-fmac.yaml` requires, and `brcmf_sdiod_oob_irqhandler()` disables this level-triggered interrupt until the work has been done.

For USB, mt76 keeps a set of receive URBs permanently submitted. USB adds one hazard: the device can disappear at any moment, so every path must survive `-ENODEV`.
:::

## A radio inside the SoC boots as a remote processor

- No enumerable bus: the device tree describes registers, interrupts, and memory
- ath11k on AHB finds its processor through the `qcom,rproc` property, then calls `rproc_boot()`
- Firmware needs reserved memory that Linux must not touch
- mt7981 and mt7986: built-in MAC, `CONFIG_MT798X_WMAC`, driven by the mt7915 code

::: embedded
On these parts the Wi-Fi firmware is loaded by the remoteproc framework, from its own path. A working `ath11k` module with a missing remoteproc image looks like a Wi-Fi bug, but is not one.
:::

::: notes
Access point SoCs integrate the MAC and baseband, and keep only the radio front end outside. The driver code is shared with the PCIe version of the same generation; only the bus glue differs. ath11k has `ahb.c` next to `pci.c`, and `ATH11K_AHB` depends on `REMOTEPROC`.

After the processor has booted, host and firmware still have to agree on memory regions and board data. Qualcomm parts do this with QMI messages over the QRTR transport, which explains the `select QRTR` lines in `Kconfig`, and the extra modules you will need in an initramfs.

Debugging changes too: there is no `lspci`. Start from `/sys/class/remoteproc/`, from the reserved-memory nodes of the device tree, and from the clock and reset providers. Module 23 returns to board bring-up.
:::

## Firmware speaks in commands and events

| Family | Command | Asynchronous event |
|---|---|---|
| iwlwifi | `struct iwl_host_cmd`, group and command ID | notification in a receive buffer |
| ath10k to ath12k | WMI, `ath12k_wmi_cmd_send()`, TLV body | WMI event, for example `WMI_READY_EVENTID` |
| mt76 | MCU message, `mt76_mcu_send_and_get_msg()` | MCU event with a sequence number |
| brcmfmac | numbered command or named *iovar* | `BRCMF_E_*`, for example `BRCMF_E_LINK` |

Most commands sleep until the answer or a timeout

::: notes
Behind different names there is one pattern. The driver builds a message, sends it on a dedicated queue, sleeps, and wakes up when a response with the same sequence number arrives. This is why most control callbacks of mac80211 may sleep, and why the few atomic ones are difficult to implement.

Flow control exists here as well. `ath12k_wmi_cmd_send()` waits for transmit credits, and prints "wmi command %d timeout" when none come back. That message, or its equivalent in another driver, is usually the *first* visible sign of a dead firmware. The command it names is a victim, not the culprit.

brcmfmac iovars are strings, for example `mpc` for minimum power consumption, set through `brcmf_fil_iovar_int_set()`. That makes its traces pleasant to read.

::: security
This interface is a trust boundary in both directions. Events come from a processor that parses frames from strangers. A driver must check every length and index in an event, as it would for a network packet (Module 20).
:::
:::

## Firmware is loaded, started, then questioned

![D37. Firmware load and boot, in iwlwifi with its MLD operation mode](../diagrams/D37-firmware-boot.mmd)

::: notes
The sequence is that of iwlwifi with a Wi-Fi 7 device, but its steps exist everywhere: find a file, copy it, start the CPU, wait for a sign of life, configure, ask for capabilities, register.

The order explains several support cases. Bands, MAC address, and permitted modes come from the device, so `ieee80211_register_hw()` can only be the last step. If the firmware is missing, there is no `phy0` and no `wlan0` at all: the user reports "no Wi-Fi card", while `lspci -k` shows a bound driver.

The *alive* notification has a timeout. When it expires, `iwl_mld_load_fw_wait_alive()` collects a dump and gives up. On a new board, a failure at this point often means that power, reset, or clocks are wrong, not the file.

`request_firmware_nowait()` returns immediately and calls back later. A built-in driver asks before the root file system is mounted. Hence the usual advice: build the driver as a module, or put the firmware into the initramfs, or into the kernel with `CONFIG_EXTRA_FIRMWARE`.
:::

## A driver asks for the newest firmware it knows

- iwlwifi tries from the maximum API down to the minimum: `...-c107.ucode`, `c106`, and so on
- rtw89 counts a *format* down, then reads features from the file
- Unknown newer files are ignored; files below the minimum are refused
- `modinfo -F firmware <module>` lists what a build may request

::: pitfall
A new kernel with an old linux-firmware package runs an old firmware, silently. Record both versions in every bug report.
:::

::: notes
`iwl_request_firmware()` starts from the highest version supported by both the MAC and the radio part, and decrements after each miss. For the `bz` family, 7.3 accepts cores 102 to 107 (`IWL_BZ_UCODE_CORE_MIN` and `_MAX`). The `c` prefix is recent: files used to carry an API number, three above the core number, which is why old and new names do not compare.

The kernel looks for a file in `/lib/firmware/updates/<release>/`, `/lib/firmware/updates/`, `/lib/firmware/<release>/`, then `/lib/firmware/`. A custom path given to `firmware_class.path` comes first. The `updates` directory is a convenient place for a test firmware that must not be overwritten by a package update.

The "Direct firmware load for ... failed with error -2" lines of a normal boot are this search at work. Only the last one matters. `ethtool -i wlan0` tells which version finally runs.

`modinfo` shows the maximum version only, as declared by `MODULE_FIRMWARE()`. An image builder that copies just these files works until somebody updates the kernel alone.
:::

## Board data adapts one firmware to one product

| Data | Example | Chosen by |
|---|---|---|
| Firmware image | `amss.bin`, `m3.bin` (ath12k) | chip and revision |
| Board file | `board-2.bin`, a container of many | IDs and `variant` string |
| NVRAM | `brcmfmac43455-sdio.<board>.txt` | board type from device tree or DMI |
| Regulatory blob | `clm_blob` (brcmfmac), `regdb.bin` (ath12k) | chip, country |
| Calibration | OTP, EEPROM, `caldata.bin`, nvmem cell | each unit |

::: pitfall
Wrong board data still works, at the wrong power. It fails in the certification laboratory, or in the field.
:::

::: notes
The firmware knows the chip. It does not know your antenna, your front end, or your crystal. Those come from board data, shared by all units of a product, and from calibration data, unique to each unit.

ath12k builds a name such as `bus=pci,vendor=...,qmi-board-id=...,variant=...` and searches it in `board-2.bin`. When nothing matches, it tries shorter names, then `board.bin`. Read the log at the first boot of a prototype: a fallback is easy to overlook, because the link comes up anyway.

brcmfmac first tries a file with the board type in its name, taken from `brcm,board-type` or the machine compatible string (`brcm_alt_fw_path()`), then the generic file. The generic NVRAM belongs to someone else's board.

ath10k shows how many sources calibration can have: a `pre-cal` or `cal` file, an nvmem cell, a device tree property, then OTP. On an access point it usually sits in a flash partition. Protect that partition in your update system: it cannot be regenerated outside the factory.

Board data also limits transmit power, so it is part of the certified configuration. Treat it as signed content (Module 23).
:::

## A crash is a normal state, with an exit

![D38. Firmware crash and recovery](../diagrams/D38-firmware-recovery.dot)

::: notes
Firmware crashes. A good driver turns that into a short interruption. The path is common to most SoftMAC drivers: detect, stop using the device, save evidence, restart, and let mac80211 rebuild the state.

`ieee80211_restart_hw()` stops the queues, sets `in_reconfig`, and schedules `ieee80211_reconfig()`. That function calls the driver again as if for the first time: `.start`, interfaces, channel contexts, stations, keys. The association survives, and user space sees nothing except a pause (Module 7 covers the replay in detail).

iwlwifi adds an escalation in `iwl_trans_determine_restart_mode()`: first a software reset, then a new probe of the device, then a PCI function reset, then stronger ones. A back-off avoids an endless loop. After a long enough period without error, the counter returns to zero.

FullMAC drivers cannot replay, because the state was in the firmware. brcmfmac resets the bus and starts again: the interface disappears and the daemon must reconnect.

For a product, test this path on purpose. ath10k, ath11k, and ath12k have a `simulate_fw_crash` file in debugfs (debug only). Measure how long your application takes to recover, not only the driver.
:::

## devcoredump keeps the evidence for five minutes

```sh
# udev rule: hand each dump to a collector (sketch)
SUBSYSTEM=="devcoredump", ACTION=="add", RUN+="/usr/libexec/save-devcd %k"

# in the collector
cat /sys/class/devcoredump/$1/data > /var/lib/devcd/$1.bin
echo 0 > /sys/class/devcoredump/$1/data     # free the memory
```

- Used by iwlwifi, ath10k to ath12k, mt76, rtw88, rtw89, brcmfmac, mwifiex, nxpwifi
- `DEVCD_TIMEOUT` is five minutes; then the dump is gone

::: notes
Without the dump, a vendor can do little with your report. With it, the vendor sees registers, firmware memory, and the trace buffer of the embedded CPU. The time limit is the reason to collect automatically: nobody is looking when a gateway in the field crashes at three in the morning.

The kernel creates one device per dump and sends a uevent. Reading `data` returns a format known to the driver and the vendor only; writing anything to it releases the memory. A new dump of the same device is discarded while one is pending. The driver must be built with `CONFIG_WANT_DEV_COREDUMP`, which most of these options select, and `CONFIG_ALLOW_DEV_COREDUMP` must not be disabled.

The rule on the slide is a sketch that was not run in the lab image: there is no firmware to crash there.

::: security
A dump is a copy of device memory. It may contain keys, addresses, SSIDs, and pieces of user traffic. Restrict its permissions, encrypt it in transit, keep it for a limited time, and mention it in your privacy documentation.
:::
:::

## Each offload moves work, and hides it

| Offload | Declared by | What the host no longer sees |
|---|---|---|
| Crypto | `.set_key` returns 0 | plaintext and ciphertext together |
| Encapsulation | `SUPPORTS_TX_ENCAP_OFFLOAD` | 802.11 headers of data frames |
| Aggregation | `TX_AMPDU_SETUP_IN_HW` | Block Ack session setup |
| Rate control | `HAS_RATE_CONTROL` | the reason for a rate |
| Scan | `.hw_scan` | individual probe frames |
| Roaming | `WIPHY_FLAG_SUPPORTS_FW_ROAM` | the decision to roam |
| Flow offload | `.net_setup_tc` (mt7915, mt7996) | the packets themselves |

::: notes
The table reads from small to large. The last line removes the traffic from the CPU altogether: with the MediaTek WED block, an Ethernet frame goes to the radio without touching Linux. Throughput is excellent, and `tcpdump`, nftables counters, and traffic shaping see nothing. Decide with the security team whether that is acceptable.

Encapsulation offload is declared in ath10k to ath12k and in the recent mt76 chips. Among the drivers of this module, only brcmfmac sets the firmware roaming flag, and only it announces the 4-way handshake offload for PSK. In that case the pre-shared key is given to the firmware, which is worth noting in a threat model.

An offload is also a place where bugs cannot be traced. When you investigate, switch them off one by one, if the driver allows it, and note which change makes the symptom disappear.

Each offload must also survive the recovery of the previous slides. State that exists only in the device has to be rebuilt after a crash. Ask the vendor how packet numbers are kept.
:::

## One antenna, two radios: coexistence

![I11. An annotated Wi-Fi/Bluetooth combo module](../illustrations/I11-combo-module.svg)

::: notes
Most embedded products use a combo module. The chip holds two radios with separate host interfaces and firmware, but they share the 2.4 GHz band, often the antenna, and always the power supply. Both host drivers depend on one power sequence, which causes the classical fault where unloading the Bluetooth driver stops Wi-Fi.

An arbiter grants air time to one side at a time. Bluetooth audio needs a small slot every few milliseconds, so Wi-Fi at 2.4 GHz loses throughput and aggregate length while music plays. The firmware does this work. The driver mostly forwards hints and reads statistics: see `coex.c` in iwlwifi, rtw88, and rtw89, and `btcoex.c` in brcmfmac.

With `.crit_proto_start`, a network manager may ask for a short priority window during a critical exchange. brcmfmac accepts it for DHCP only: it suppresses scans and switches its coexistence mode off for the requested duration.

When you diagnose, first move Wi-Fi to 5 GHz. If the problem goes away, it is coexistence or interference. Do not reach for a module parameter such as iwlwifi's `bt_coex_active=0`: it only makes one side ignore the other.

External arbitration, between two separate chips, uses a few GPIO lines. Reserve them on the schematic early.
:::

## An out-of-tree driver is a debt with interest

- Kernel APIs change in every release: our toy driver needs five version checks between 6.1 and 7.4
- Security fixes to mac80211 may be missing from a private copy of it
- `cfg80211` misuse, private ioctls, and vendor commands leave standard tools blind
- No CVE feed covers a tarball

::: pitfall
"Supports Linux 5.10" means that it compiled once, on one kernel that has since reached its end of life.
:::

::: notes
Estimate the cost before accepting such a driver. For each kernel update, somebody must port it, test it, and check that no upstream fix to shared code is missing. Multiply by the number of updates over the life of the product: the Cyber Resilience Act makes security updates an obligation, not a choice (Module 23).

Some vendor packages, known as *backports* trees, carry their own cfg80211 and mac80211. Loading them replaces the ones of your kernel. The version of `uname -r` then says nothing about which Wi-Fi vulnerabilities are fixed. Look for `compat` modules and for symbol versions that differ from your kernel.

Count the version checks in the code of Module 17: a driver of fewer than 500 lines that uses only basic callbacks needs checks for 6.2, 6.9, 6.11, 6.13, and 6.17. A production driver uses many more interfaces.

If there is no alternative, contain it: obtain the source and the right to modify it, compile it in CI against your current and next kernels, run the tests of Module 24 on it, and give it an owner and an end date.
:::

## A checklist for a ten-year product

1. **Upstream**: driver in mainline, vendor named in `MAINTAINERS`, recent commits
2. **Firmware**: in linux-firmware, redistributable, still updated for this chip
3. **Modes**: proven by `iw phy`, with your interface combinations
4. **Security**: WPA3, protected management frames, a security contact, past response times
5. **Recovery**: crash dump and restart, tested by you
6. **Regulatory**: module certification, board data process, 6 GHz plans
7. **Supply**: lifetime commitment, second source that shares the driver

::: notes
Score each candidate with evidence, not with datasheet claims. For points 1 and 2, the Git log is enough: `git log --since=1.year -- drivers/net/wireless/<vendor>` tells who works on the driver, and whether the commits concern your chip or only newer ones. The `WHENCE` file and the history of linux-firmware tell the same for the binary. If a firmware has had no update for two years, assume that its vulnerabilities stay.

For point 3, ask for a development kit and run `iw phy`. The "valid interface combinations" section answers the question "can it be an access point while connected as a client?" better than any sales document. Check on which channels too.

For point 4, look at how the vendor handled a public case such as FragAttacks: which chips received a fix, and how long it took.

Point 7 deserves thought. Two modules with the same driver and different firmware are a realistic second source. Two different drivers mean two validations and two sets of bugs.

If the shortlist has a SoftMAC and a FullMAC part with equal scores, prefer the first when your team can debug a kernel, and the second when the host must sleep most of the time.
:::

## Source walk: read a driver in thirty minutes

| Read | Question to answer |
|---|---|
| `Kconfig`, `MAINTAINERS` | Which chips, which bus, who answers? |
| the `probe` function | What must succeed before `phy0` exists? |
| `struct ieee80211_ops` or `cfg80211_ops` | Which features are absent? |
| `ieee80211_hw_set()` calls | What does the device do by itself? |
| `interface_modes`, combinations | Which modes work together? |
| the interrupt handler | Where does data leave the bus? |
| callers of `ieee80211_restart_hw()` | What triggers recovery? |

::: notes
Form groups and give each a different driver: `ath12k`, `mt76/mt7925`, `rtw89`, `brcmfmac`. Allow thirty minutes, then let each group present its answers in three minutes. The comparison teaches more than any single driver.

Hints: in mt76, the operations are in the chip folder and the shared code one level up. In iwlwifi, start from `iwl-drv.c` for the firmware and from `mld/mac80211.c` for the operations. In brcmfmac, `brcmf_cfg80211_ops` replaces the mac80211 structure, and the last question becomes "who calls `brcmf_fw_crashed()`?"

Extra question for fast groups: which of these drivers use `ieee80211_handle_wake_tx_queue()`, and which have their own pull loop? In 7.4, ath11k and ath12k use the helper; iwlwifi `mld`, mt76, rtw88, and rtw89 have their own.
:::

## Common mistakes

- Choosing by Wi-Fi generation, then discovering that the driver lacks the mode you need
- Updating the kernel without linux-firmware, or the reverse
- Shipping with a generic board file because "it connects"
- Erasing the calibration partition with a full-flash update
- Ignoring the first crash, because the link came back
- Measuring with an offload enabled, and capturing on the host

::: notes
Ask who has met the third one. The symptom is a range that is worse than that of the evaluation kit, with no error anywhere. Compare the file names in the boot log with those delivered by the module maker.

About the fifth: a recovery that works hides a defect. Count the restarts and export the counter. `dmesg` contains "Hardware restart was requested", printed by `ieee80211_restart_hw()`, for all SoftMAC drivers, so a single pattern in your log pipeline covers a mixed fleet.

There is no lab for this module. Module 17 follows directly, and its two labs build the driver half of diagram D36.
:::

## Summary and review questions

The driver is public evidence. The firmware, board data, and vendor behavior decide the rest.

1. Name the three parts of a Wi-Fi driver.
2. How do you check that a chip supports MLO as an access point?
3. Why is there no `phy0` when the firmware file is missing?
4. What is the difference between board data and calibration data?
5. Who rebuilds stations and keys after a SoftMAC firmware crash?
6. Which two versions belong in every Wi-Fi bug report?

::: notes
**Answers**

1. The control part with the command layer, the data path, and the bus glue.
2. Find the condition that sets `WIPHY_FLAG_SUPPORTS_MLO`, check that the chip meets it, and look for `NL80211_IFTYPE_AP` in the driver's extended capabilities per interface type. Then confirm on hardware.
3. Capabilities and addresses come from the running firmware, so registration with mac80211 is the last step of the boot.
4. Board data describes the design and is the same for all units. Calibration data was measured on one unit.
5. mac80211, in `ieee80211_reconfig()`, by calling the driver's callbacks again. A FullMAC device loses this state, and the daemon must reconnect.
6. The kernel version and the firmware version (`ethtool -i`).
:::
