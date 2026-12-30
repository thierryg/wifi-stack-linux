---
module: 23
title: Embedded integration and compliance
part: VI
minutes: 90
slides: 20
labs: L22
kernel: 7.3
---

## What does it take to ship Wi-Fi and maintain it?

After this module you can:

- bring up a module in an order that isolates each failure
- describe power sequencing, interrupts, and calibration in the device tree
- build an image with the right firmware, licenses, and regulatory data
- design a factory test, and an update that cannot separate matching parts
- list what the EU and US rules require, with their dates

::: notes
Shipping Wi-Fi is mostly integration work: five or six small files, three power signals, and two sets of rules. Each one is simple, and each one can cost weeks when it is discovered late.

The module has three parts. The first covers hardware bring-up: power, device tree, calibration. The second covers the software product: kernel configuration, distribution, boot time, factory, updates. The third covers compliance and maintenance.

Regulatory slides give references and dates checked in December 2026. They are engineering information, not legal advice. Use them to ask your certification laboratory and your legal department precise questions, early.

SDIO with brcmfmac is the main example, because it exercises every mechanism. PCIe and SoC radios are covered where they differ.
:::

## Bring up in one order, and prove each step

| Step | Proof | If it fails |
|---|---|---|
| 1. Power, clock, reset | oscilloscope: rails, 32.768 kHz, enable | schematic, regulator, polarity |
| 2. Enumeration | `mmc1: new ... SDIO card`, `lspci` | pull-ups, voltage, power sequence |
| 3. Driver probe | `modalias` matches, driver bound | Kconfig, device tree |
| 4. Firmware | version in `dmesg` | file name, path, timing |
| 5. Scan | `iw dev wlan0 scan` finds APs | antenna, calibration, country |
| 6. Association | `authorized: yes` | daemon, PMF, clock accuracy |

::: notes
Do not go to step *n*+1 before step *n* is proven. Most lost weeks come from debugging firmware loading on a board whose reset line is inverted.

*Step 1* belongs to the oscilloscope. Check the order and the delays against the module's data sheet, at cold boot *and* after a reboot: a module that keeps power across a reboot starts in an unknown state.

*Step 2* needs no Wi-Fi driver at all. `/sys/kernel/debug/mmc1/ios` shows clock, width, and voltage. For PCIe, look at the link state.

*Step 3*: `cat /sys/bus/sdio/devices/*/modalias`, then `modprobe -R <alias>` tells which module claims it.

*Step 5* tests the receive path and the antenna. Compare the signal with a reference device at the same place: a 20 dB difference means an antenna connector or a wrong board file, not a software problem.

*Step 6* may fail with a good radio if the oscillator is out of tolerance, or if the RTC is wrong and an EAP certificate seems not yet valid.

Keep this table with the measured values in the project. It is the first thing to repeat when a second batch of boards fails. Appendix M contains the complete checklist.
:::

## An SDIO module needs six signals besides the bus

![I14. Annotated reference board](../illustrations/I14-sdio-reference-board.svg)

::: notes
Go around the board and name the owner of each signal in Linux.

- *vmmc* and *vqmmc*: module supply and I/O voltage. The MMC core controls them through the regulator framework, as `vmmc-supply` and `vqmmc-supply` of the host.
- *Enable or reset*: owned by `mmc-pwrseq`. Without it, the MMC core sees an empty slot and the Wi-Fi driver never probes. This is the central difficulty: *the driver cannot power its own device, because it is loaded only after the device answers*.
- *32.768 kHz clock*: keeps time during sleep. It must run before reset is released. If it is absent, some modules fail to start, and others start but miss beacons in power save.
- *HOST_WAKE*: out-of-band interrupt. It allows the SDIO clock to stop, and it wakes the system.
- *Bluetooth* shares the module, sometimes the supply, and has its own enable. Releasing one must not switch off the other.
- *Antenna*: also a compliance item, since the certification covers specific antenna types.

At the bottom, the non-volatile data: a MAC address and calibration for each unit, board parameters for each design, regulatory limits for each country. Three files with three different owners.
:::

## The MMC core powers the module before any driver exists

![D53. SDIO module power-up](../diagrams/D53-sdio-power-up.mmd)

::: notes
The sequence follows `mmc_power_up()` in `drivers/mmc/core/core.c` and `pwrseq_simple.c`.

`pre_power_on` enables the external clock and asserts reset while the supply is still off. Then the core applies power and waits. `post_power_on` releases reset and waits `post-power-on-delay-ms`. Only then does the core start the SD clock at the identification frequency and send CMD5, which asks whether an SDIO card is present.

The delay after reset is the parameter that people forget. The module's internal ROM needs time to start. If CMD5 arrives too early, there is no answer, and the slot is declared empty. The failure often depends on temperature. Take the value from the data sheet, not from another board.

After enumeration, the SDIO bus matches the vendor and device IDs. brcmfmac binds to functions 1 and 2, uploads the firmware image and NVRAM text to the RAM of the chip, waits for its ready message, sends the regulatory data (CLM), and registers the wiphy.

On suspend, the driver asks for `MMC_PM_KEEP_POWER` when Wake-on-WLAN is active. Without it, the module loses its firmware, and the whole sequence starts again on resume (Module 13).
:::

## Two power sequencing frameworks coexist

| | `mmc-pwrseq` | `pwrseq` subsystem |
|---|---|---|
| Code | MMC core, `pwrseq_*.c` | `drivers/power/sequencing/` |
| For | SDIO modules | PCIe modules, shared Wi-Fi and Bluetooth |
| Used by | MMC core | PCI power control, Bluetooth driver |
| Bindings | `mmc-pwrseq-simple` | `qcom,*-pmu`, M.2 connector |
| Shares power | no | yes, reference-counted units |

::: notes
Checked in the 7.3 tree. The MMC bindings are `mmc-pwrseq-simple`, `mmc-pwrseq-sd8787` (also for WILC1000), and `mmc-pwrseq-emmc`; the M.2 one is `pcie-m2-e-connector`. `drivers/power/sequencing/` holds the core and providers for Qualcomm WCN chips (`pwrseq-qcom-wcn.c`), PCIe M.2 slots (`pwrseq-pcie-m2.c`), and one GPU. SDIO is not among them: `mmc-pwrseq` is still the right answer for an SDIO module.

*Why a new framework?* On a WCN6855, Wi-Fi is on PCIe and Bluetooth on a UART, but both take power from one power management unit. Neither driver may switch it off alone. The provider describes *units* (regulators, clock, enable pins) with dependencies, and *targets* (`wlan`, `bluetooth`) that consumers enable. Units are counted, and the enable-pin timing is respected in both orders. Examples from the source: 60 ms after power-up for QCA6390, 50 ms for WCN6855, 100 ms for WCN7850.

On the PCI side, `CONFIG_PCI_PWRCTRL_PWRSEQ` powers the device before the bus is scanned, which solves the same chicken-and-egg problem as on SDIO.

The M.2 binding describes a Key E connector in the board's device tree: supplies, the 32.768 kHz clock, the `w-disable` signals, and the PCIe, SDIO, USB, and UART ports. The module itself remains replaceable.

::: older
The `pwrseq` subsystem was merged in 6.11: `drivers/power/sequencing/core.c` is absent from 6.10. Before that, boards used always-on regulators, or `mmc-pwrseq` for SDIO.
:::
:::

## Device tree: SDIO describes power, bus, and interrupt

```dts
/* Fragment, 7.3 bindings: mmc-pwrseq-simple, brcm,bcm4329-fmac */
wifi_pwrseq: wifi-pwrseq {
	compatible = "mmc-pwrseq-simple";
	reset-gpios = <&gpio1 10 GPIO_ACTIVE_LOW>;
	clocks = <&rtc_clk32k>;
	clock-names = "ext_clock";
	post-power-on-delay-ms = <200>;	/* data sheet */
};
&mmc1 {
	bus-width = <4>;
	non-removable;
	mmc-pwrseq = <&wifi_pwrseq>;
	vmmc-supply = <&vcc_wifi>;	/* also: vqmmc-supply */
	wifi@1 {	/* parent: #address-cells = <1>, #size-cells = <0> */
		compatible = "brcm,bcm4329-fmac";
		reg = <1>;
		interrupts-extended = <&gpio1 12 IRQ_TYPE_LEVEL_HIGH>;
		interrupt-names = "host-wake";
	};
};
```

::: notes
Read it from the inside out. `reg = <1>` is the SDIO function number, not an address. The `compatible` string in the child node is not what binds the driver: SDIO IDs do that. It lets the driver find its properties, here the interrupt.

*Polarity* is the most frequent error. `reset-gpios` describes the reset function: with an active-low reset pin, or a WL_REG_ON pin that enables when high, the flag is `GPIO_ACTIVE_LOW`, because the asserted state, "in reset", is the low level.

*Interrupt type* must match the firmware. If brcmfmac finds the interrupt, it requests it as `brcmf_oob_intr`, visible in `/proc/interrupts`. Otherwise it uses the in-band SDIO interrupt.

Useful additions: `vqmmc-supply` for 1.8 V signaling, `keep-power-in-suspend` and `wakeup-source` for Wake-on-WLAN, `sd-uhs-sdr104` and `max-frequency` for speed, `cap-power-off-card` where the slot supports it.

Validate before booting. The schema catches misspelled properties, which the kernel silently ignores:

    make dtbs_check DT_SCHEMA_FILES=net/wireless/brcm,bcm4329-fmac.yaml

This fragment was written against the bindings and was not booted on hardware. Appendix K has more examples.
:::

## PCIe and SoC radios describe supplies, memory, and limits

```dts
/* Abridged from the example in qcom,ath11k-pci.yaml, 7.3 */
wifi@0 {
	compatible = "pci17cb,1103";
	reg = <0x10000 0x0 0x0 0x0 0x0>;
	vddaon-supply = <&vreg_pmu_aon_0p8>;
	vddpcie1p8-supply = <&vreg_pmu_pcie_1p8>;
	/* ... seven more supplies ... */
	qcom,calibration-variant = "LE_X13S";
};
```

- **PCIe**: device enumerates by itself; the node adds supplies, calibration, NVMEM, wake
- **SoC radio**: a platform device; registers, interrupts, clocks, resets, and *reserved memory* for the firmware

::: notes
A PCIe device needs no node to work on a PC. On an embedded board the node carries what PCIe cannot discover: supplies for the power sequencing framework, the calibration variant, and data cells. The compatible string is made from the vendor and device IDs.

`qcom,calibration-variant` selects the right entry in the `board-2.bin` container. If the message in the log says that board data was not found, or if the signal is 10 dB too low, this property is the first suspect. Send new board data to the vendor's maintainers so that it reaches linux-firmware.

Integrated radios, for example the AHB variants of ath11k or the MediaTek `wmac` blocks, are described completely in the device tree. Their firmware may run on a remote processor and use reserved memory: a wrong region gives random crashes, not a clean error.

*Wake-up*: on PCIe, the WAKE# signal or a PME message is handled by the PCI core. Enable it with `iw phy phy0 wowlan enable magic-packet`, then test with a real suspend.

Follow the bindings in `Documentation/devicetree/bindings/net/wireless/`. Vendor kernels often use private properties that mainline drivers do not read.
:::

## Each unit has its own address, calibration, and limits

```dts
/* Generic pattern; cell names come from each driver's binding */
wifi@0,0 {
	reg = <0x0000 0 0 0 0>;
	nvmem-cells = <&eeprom_wifi>, <&macaddr_wifi>;
	nvmem-cell-names = "eeprom", "mac-address";
	ieee80211-freq-limit = <5170000 5250000>;	/* kHz */
};
```

- **MAC**: `of_get_mac_address()` reads properties, then NVMEM
- **Calibration**: `eeprom` (mt76), `calibration` (ath9k, ath10k)
- **`ieee80211-freq-limit`**: hardware filters, not a country rule

::: notes
Without a stored address, many drivers generate a random one at each boot. DHCP leases, allow lists, and support tools then fail in confusing ways. Allocate addresses from your own block, and reserve several per device: each additional interface, and each MLO link, needs one.

NVMEM hides the storage: an MTD partition, an EEPROM, an eMMC boot area, or fuses. The provider may load after the Wi-Fi driver. In that case the driver must return `-EPROBE_DEFER`; brcmfmac and mt76 pass it on. If you see a random address only on some boots, suspect a driver that ignores this error.

Calibration contains power offsets, crystal trimming, and thermal tables for *this* unit. With generic data, the device often works, but its transmit power is wrong: a compliance problem that no functional test finds. Fail the factory test if the calibration is missing or if its checksum is wrong.

`ieee80211-freq-limit` disables channels outside the ranges (`wiphy_read_of_freq_limits()`). Use it for a tri-band router whose two 5 GHz radios have filters for different halves of the band. For country rules, use the regulatory database.

::: security
Write-protect the factory partition after production. If it is writable, a compromised system can change its identity or its calibration.
:::
:::

## Kernel configuration: modules make firmware timing easy

| Choice | Consequence |
|---|---|
| Driver as **module** (`=m`) | probes after the root file system is mounted: firmware is there |
| Driver **built in** (`=y`) | probes early: firmware must be in the kernel or initramfs |
| `CONFIG_EXTRA_FIRMWARE` | embeds the file, and its license, in the kernel image |
| `CONFIG_CFG80211=y` | `regulatory.db` is also requested early |

::: pitfall
`Direct firmware load for ... failed with error -2` at 1.2 s of uptime, while the file exists in `/lib/firmware`, is a timing problem.
:::

::: notes
Error -2 is ENOENT. The file existed on a file system that was not mounted yet. Three solutions: build the driver as a module, put the firmware in the initramfs, or embed it. The first is right for nearly all products. It also allows an update of the driver without the kernel image, with signed modules.

The same applies to the regulatory database: "failed to load regulatory.db" in the log leaves the world domain until something reloads it. cfg80211 reads `/lib/firmware/regulatory.db` and its signature `.p7s`, and `CONFIG_CFG80211_REQUIRE_SIGNED_REGDB` (on by default) rejects a file with a bad signature.

*Product configuration*: only the driver you use, `CONFIG_NL80211_TESTMODE=n`, no debugfs, no `CFG80211_WEXT` unless an old tool needs it. `CFG80211_CERTIFICATION_ONUS` is an explicit statement: its help text reserves it for integrators who have verified compliance themselves.

*Debug configuration*: mac80211 debugfs, message tracing, lockdep, KASAN. Keep it buildable, since you will need it on the day of a field failure. Appendix I has both fragments.

Compressed firmware (`.zst`, `.xz`) requires `CONFIG_FW_LOADER_COMPRESS`.
:::

## Yocto and Buildroot: ship only what the board loads

| Item | Yocto (OE-core) | Buildroot |
|---|---|---|
| Firmware | `linux-firmware-bcm43455`, one package per chip | `BR2_PACKAGE_LINUX_FIRMWARE_*` |
| License text | `linux-firmware-*-license` packages | `make legal-info` |
| Regulatory data | `wireless-regdb-static` | `BR2_PACKAGE_WIRELESS_REGDB` |
| Board data | your recipe, your layer | rootfs overlay |
| Daemon options | `.bbappend` with a `defconfig` | package options |

```sh
# On the target: which files does the driver really request?
dmesg | grep -iE 'firmware|clm|nvram|regulatory'
modinfo -F firmware brcmfmac | head
```

::: notes
The complete linux-firmware repository takes more than a gigabyte. Both build systems split it. Package names were checked in the OE-core `linux-firmware_20261124.bb` recipe and in the Buildroot `linux-firmware` options in December 2026; `wireless-regdb-static` is the variant for kernels that load the database directly.

`modinfo -F firmware` lists what the driver declares, but not the board-specific names computed at run time. brcmfmac builds them from the root `compatible`: `brcmfmac43455-sdio.<board>.bin`, `.txt`, `.clm_blob`, then falls back to the name without board. Without the CLM file it logs "no clm_blob available", and may offer fewer channels.

*Licenses.* Firmware is redistributable under conditions, commonly: unmodified, with the license text, sometimes only for use with the vendor's hardware. The files belong in your SBOM with version and hash, like any other component.

*Daemon build.* wpa_supplicant and hostapd are configured at compile time. Start from the upstream `defconfig` and remove unused parts: WPS, P2P, WEP, unused EAP methods. Each removed parser is attack surface that needs no patching (Module 20).

Keep the regulatory database current: it is a small package with frequent releases, and an update can change the legality of the product.
:::

## Boot to connected: measure the five phases first

| Phase | Lever |
|---|---|
| Power sequence | exact data sheet delays, not "safe" ones |
| Driver probe | asynchronous probe, no needless deferral |
| Firmware load | fast storage, small file, compression measured |
| Scan | saved frequency first: `scan_freq`, `freq_list` |
| Connect and address | cached PMK, FT; DHCP rapid commit or saved lease |

```sh
dmesg | grep -E 'mmc1|brcmf|wlan0'            # kernel phases
iw event -t                                   # scan, auth, assoc, port
systemd-analyze critical-chain wpa_supplicant@wlan0.service
```

::: notes
Take one trace from power-on to the first useful packet, and place each phase on a time line. The scan usually dominates: a full scan over 2.4, 5, and 6 GHz takes several seconds because of passive channels. In the lab capture of Module 21, the scan took 3.7 s and the connection 18 ms.

*Known network.* Store the last frequency and BSSID, try them first for a few hundred milliseconds, then fall back to a full scan. Never remove the fallback: the AP changes its channel.

*Probe.* `PROBE_PREFER_ASYNCHRONOUS` in a driver, or `driver_async_probe=<name>` on the command line, lets other devices continue. Some drivers already load firmware asynchronously, for example rtw88 with `request_firmware_nowait()`. Then probe success does not mean that the interface exists, so wait for a netlink or udev event and not for a fixed delay.

*SAE* costs CPU time on a small core. A cached PMK avoids a new exchange on reconnection, and hash-to-element precomputes the password element.

*Suspend instead of boot.* With Wake-on-WLAN, the association survives, and "connected" takes the resume time only.

Do not start the daemon before the regulatory domain is known. A scan under the world domain wastes a cycle, and then restarts.
:::

## Factory test: calibrate, verify, then lock the door

1. Load the **test firmware** or start the factory mode
2. **Calibrate** transmit power and crystal, per band and chain
3. **Verify** with a tester: power, EVM, sensitivity, frequency error
4. **Write** MAC address and calibration, with a checksum
5. Boot the **product firmware**, associate with a reference AP
6. **Lock**: write-protect data, remove test firmware and tools

::: security
A test mode can transmit continuously, outside legal limits. It must not be reachable in the product.
:::

::: notes
In Linux, factory tools reach the firmware mainly through `NL80211_CMD_TESTMODE`, which requires `CONFIG_NL80211_TESTMODE`. Its help text is direct: enable it only for kernels built for that purpose. Other paths are vendor commands and driver options such as `ftm_mode` of ath11k and ath12k ("Boots up in factory test mode").

This suggests two images: a *factory image* with test mode, signed with a separate key that production devices refuse after locking, and the *product image* without it. Verify the lock as the last station of the line: try to start the test mode, and fail the unit if it works.

*What to measure per unit* is a trade between time and risk. A typical line measures power and EVM on a few channels per band, and sensitivity at one rate. Golden units, measured each morning, detect a drifting test station before it rejects or accepts a whole batch.

*Association test in a shielded box*: signal within a window, not just "connected". A missing antenna still connects at one meter.

Store the results with the serial number. They help to answer the question "was this unit bad from the start?", and they belong to the technical documentation that shows consistent production.
:::

## Kernel, firmware, and board data must move together

![D54. Build and update chain](../diagrams/D54-update-chain.mmd)

::: notes
A driver negotiates an interface with its firmware. A new firmware file with an old driver, or the reverse, fails in subtle ways: a missing feature, a changed structure, a crash after hours. So the *unit of update* is the set, which is signed, tested, and versioned as a whole.

An A/B layout gives this almost for free, provided that `/lib/firmware` lives in the slot and not on a shared data partition. Per-unit data is the opposite: it never belongs in an image, and no update may erase it.

*Radio health check.* "The system booted" is not enough for a device whose only link is Wi-Fi: an update that breaks Wi-Fi also breaks the path for the next update. Before the slot is marked good, check that the interface exists, that the firmware version is the expected one, that a scan returns at least one BSS, and that a connection succeeds *if it succeeded before the update*. Otherwise the watchdog restarts into the previous slot. Distinguish "the AP is off" from "the radio is broken", or a power cut at the user's home will roll back the fleet.

*Downgrade.* Rollback protection, which blocks vulnerable old versions, conflicts with rollback for robustness. Allow the previous version until the new one is confirmed, then advance the counter.

*Migration.* Configuration formats change: test the old configuration with the new daemon, in CI.
:::

## EU: the Radio Equipment Directive now covers security

| Text | Effect | Date |
|---|---|---|
| Directive 2014/53/EU | safety, EMC, spectrum: Article 3(1), 3(2) | in force |
| Delegated Reg. (EU) 2022/30 | activates 3(3)(d), (e), (f): network, privacy, fraud | applies since **1 Aug 2025** |
| Impl. Decision (EU) 2025/138 | cites **EN 18031-1, -2, -3:2024**, *with restrictions* | 30 Jan 2025 |
| Delegated Reg. (EU) 2026/339 | repeals 2022/30, as the CRA takes over | **11 Dec 2027** |

- A Wi-Fi product connected to the Internet is in scope of 3(3)(d)

::: notes
References: 2022/30 is in OJ L 7, 12.1.2022, p. 6. Its date was moved to 1 August 2025 by Delegated Regulation (EU) 2023/2444 (OJ L, 2023/2444, 27.10.2023). The standards are cited in OJ L, 2025/138, 30.1.2025. The repeal is in OJ L, 2026/339, 29.4.2026. Equipment placed on the market between 1 August 2025 and 10 December 2027 stays subject to the old text for market surveillance.

*The three parts of EN 18031*: part 1 for Internet-connected equipment (network protection), part 2 for equipment that processes personal data, including childcare, toys, and wearables, part 3 for equipment that processes virtual money.

*"With restrictions" matters.* Conformity with a cited standard gives a presumption of conformity. The decision removes it in these cases:

- the "rationale" and "guidance" sections never give a presumption
- all parts: when the user may choose not to set and use a password (clauses 6.2.5.1 and 6.2.5.2)
- part 2: for parental or guardian access control (6.1.3 to 6.1.6)
- part 3: for the secure update criteria (6.3.2.4)

Without the presumption, the manufacturer needs a notified body for these requirements. A device with an *optional* password is the typical case. Requiring the user to set one avoids it.

Two later amendments of the list, (EU) 2025/2499 and (EU) 2026/2003, do not mention EN 18031. The consolidated list could not be consulted, so check it before a declaration.
:::

## EU: the Cyber Resilience Act adds duties for years

| From | Obligation, Regulation (EU) 2024/2847 |
|---|---|
| **11 Jun 2026** | rules for conformity assessment bodies (Chapter IV) |
| **11 Sep 2026** | report exploited vulnerabilities and severe incidents (Article 14) |
| **11 Dec 2027** | all other requirements, CE marking under the CRA |

- Early warning **24 h**, notification **72 h**, final report within **14 days** of a fix
- Support period: at least **5 years**, or the expected use time if shorter
- Annex III class I includes *network interfaces*, *routers*, *operating systems*

::: notes
Reference: OJ L, 2024/2847, 20.11.2024; dates in Article 71. Reporting is *already in application*, and Article 69(3) extends it to products placed on the market before December 2027. Ask who in your company receives a report on a Saturday, and who has access to the ENISA single reporting platform.

The 14 days run from the availability of a corrective measure, for an actively exploited vulnerability. For a severe incident, the final report is due within one month after the notification.

*Annex I, Part I, for a Wi-Fi product*: no known exploitable vulnerability at release, secure default configuration, automatic security updates with an opt-out, protected communication, limited attack surface, security logging with an opt-out for the user.

*Annex I, Part II*: a machine-readable SBOM that covers at least the top-level dependencies, a policy for coordinated disclosure, and secure distribution of updates. Each update must stay available for at least ten years, or for the rest of the support period if that is longer (Article 13(9)).

*Class I* products need harmonized standards, common specifications, or a certification scheme for self-assessment; otherwise a third party is involved. Whether your product is itself an "important product" depends on its core function: a thermostat that contains a Wi-Fi module does not become a network interface.

Products already on the market before 11 December 2027 follow the other requirements only after a substantial modification. A pending proposal, the Digital Omnibus (2025/0360(COD)), could change details; no adoption was found in December 2026.
:::

## US: a certified module helps, with conditions

| Rule | Requirement |
|---|---|
| 47 CFR 15.212 | modular approval: shielding, regulated supply, buffered inputs, defined antennas |
| Same | outside label: "Contains FCC ID: ..." |
| 47 CFR 15.407(i) | U-NII devices: security against unauthorized software changes |
| 47 CFR 15.202 | client devices transmit under control of a master |
| 47 CFR 2.1043 | permissive changes: classes I, II, III |

- **Covered List, March 2026**: consumer routers produced abroad

::: notes
Text consulted in the eCFR as of 1 December 2026.

*Modular approval* lets the host product use the module's certification, if the conditions of the grant are met: same antenna type with equal or lower gain, and the RF exposure conditions. The host still needs its own test of unintentional emissions. A *limited* modular approval adds conditions specified in the grant. Read the grant before the layout, not after.

*Software control.* 15.407(i) requires security features so that third parties cannot make the device operate outside its authorized parameters. The rule does not demand a locked operating system. A common architecture enforces limits in signed firmware and signed regulatory data and leaves Linux open. The application describes the method. FCC guidance on this exists in KDB publication 594280; its current revision was not verified here.

*Permissive changes.* Class I: no degradation, no filing. Class II: degraded but compliant, filing. Class III: software change in a software-defined radio that affects RF parameters.

*Covered List.* DA 26-278 (23 March 2026) added routers produced in a foreign country, except those with a conditional approval from the Department of War or of Homeland Security. New authorizations are not possible for covered equipment. Software and firmware updates of routers authorized earlier are permitted under a waiver, extended to 1 January 2029 by DA 26-454. FCC 26-50 (22 July 2026) extends the rules to certain components, including modular transmitters. This topic moves fast: obtain advice for your supply chain.
:::

## Maintenance is decided when you choose the chip

| Question to the supplier | Good answer |
|---|---|
| Is the driver in mainline? | yes, with active commits |
| Is the firmware in linux-firmware? | yes, redistributable |
| Who fixes the firmware after year 3? | named contract, end date in writing |
| How are security defects announced? | advisory list, embargo process |
| Which kernels do you test? | current longterm releases |

- Longterm in December 2026: **6.18**, 6.12, 6.6, 6.1
- 7.3 is a stable release, *not* longterm

::: notes
Compare two dates: the end of your support period, at least five years under the CRA, and the end of the vendor's firmware support. If the second is earlier, you hold a liability that no kernel update can solve, because you cannot patch a signed firmware image.

*Three strategies*

1. *Follow longterm releases with a mainline driver.* Lowest cost. Security fixes arrive with the stable updates. Plan a move to a new longterm release during the life of the product.
2. *Use backports.* The backports project makes a newer wireless stack available on an older kernel. You get new hardware support, but you now maintain a combination that few others test.
3. *Vendor driver out of tree.* Fast start. After two years, each kernel update becomes a port, and mac80211 or cfg80211 changes break it: in-kernel interfaces are not stable. Such a driver also gets no upstream review.

*Monitor.* Subscribe to linux-firmware commits, hostap security advisories (w1.fi/security), kernel CVE announcements, and the vendor's list. Match them against the SBOM automatically (Module 24).

*Plan the end.* Announce the end of support date at purchase, as Article 13 of the CRA requires, and decide what a device does afterward: a radio with known holes should at least refuse to act as an access point.

::: older
5.15 and 5.10 reached the end of life. A product that still uses them has no upstream fixes.
:::
:::

## Source walk: from power to firmware names

| Read | Question to answer |
|---|---|
| `mmc_power_up()`, `drivers/mmc/core/core.c` | Between which two calls is reset released? |
| `mmc_pwrseq_simple_post_power_on()` | GPIO or reset controller: who decides? |
| `pwrseq-qcom-wcn.c`, target data | Which units do Wi-Fi and Bluetooth share? |
| `brcmf_of_probe()`, `brcmfmac/of.c` | Where does the board type come from? |
| `wiphy_read_of_freq_limits()`, `net/wireless/of.c` | What happens to a channel outside the range? |

::: notes
Allow ten minutes. Give participants the module's data sheet timing (any public one) and ask them to match each delay with a line of source code or a device tree property.

Answers. Reset is released in `mmc_pwrseq_post_power_on()`, after the supply is stable and before the SD clock starts. The simple provider uses the reset controller framework when the node describes exactly one reset line, and falls back to GPIOs otherwise. The regulators and the clock are the shared units in the Qualcomm provider, while each function has its own enable pin. The board type is `brcm,board-type` if present, and otherwise the root node's first `compatible`, with "/" replaced by "-". Channels outside the frequency limits get the `IEEE80211_CHAN_DISABLED` flag, so user space sees them as disabled.

The last answer explains a frequent support question: "the country allows channel 100, why is it disabled?" Regulatory data is only one of three sources, with the device tree and the firmware.
:::

## Common mistakes

- "Safe" 1 s delays in the power sequence, on each boot and resume
- Inverted reset polarity, hidden by a bootloader that enables the pin
- Generic calibration or NVRAM copied from an evaluation kit
- `/lib/firmware` on a partition that updates separately
- Factory test mode left in the product kernel
- Compliance work started after the design freeze
- An SBOM without the Wi-Fi firmware

::: notes
The second mistake deserves an explanation. A bootloader that supports Wi-Fi or network boot may leave the module enabled. Linux works, although its device tree is wrong, until a new bootloader or a suspend cycle exposes the error. Test Linux with a bootloader that leaves the module off.

The third is a compliance issue. NVRAM contains front-end parameters and maximum power for a *specific* board. The evaluation kit's file on your board can exceed the limits, or lose half of the range.

Lab L22 follows (35 minutes, hardware). Participants write the device tree nodes for an SDIO module, choose the firmware files, and bring the interface up in the order of the first table. The deliverable is the completed bring-up table, with a proof for each step. Without a board, the device tree schema check and the analysis of recorded boot logs remain useful exercises.

Before the lab, remind everyone: power off before touching connectors, and never transmit without an antenna or a load.
:::

## Summary and review questions

Prove each bring-up step, version the matching parts together, and treat rules and support dates as design inputs.

1. Why can the Wi-Fi driver not power its own SDIO module?
2. When do you use the `pwrseq` subsystem instead of `mmc-pwrseq`?
3. A firmware file exists, but loading fails with -2 at boot. Why?
4. Which data must an update never replace?
5. An optional password: what changes under EN 18031?
6. Which CRA obligation already applies in December 2026?

::: notes
**Answers**

1. The SDIO core loads or binds the driver only after the card answers CMD5. An unpowered module does not answer. So the MMC core must power it first, using `mmc-pwrseq`.
2. For modules whose power is shared by independent drivers, or that must be powered before a PCI scan: Qualcomm WCN chips and M.2 slots in 7.3. SDIO modules use `mmc-pwrseq`.
3. The driver is built in and probes before the root file system is mounted. Build it as a module, or put the firmware in the initramfs.
4. The per-unit factory data: MAC addresses, calibration, and keys or certificates unique to the device.
5. The harmonized standard no longer gives a presumption of conformity for the related requirement, because the Commission cited it with a restriction. The manufacturer needs a notified body, or changes the design so that a password must be set.
6. Article 14: reporting of actively exploited vulnerabilities and severe incidents, since 11 September 2026. The rules on conformity assessment bodies also apply, since 11 June 2026, but they do not address manufacturers.
:::
