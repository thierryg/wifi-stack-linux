# L22. Integrate an SDIO module

| | |
|---|---|
| Module | 23, Embedded integration and compliance |
| Duration | 35 minutes |
| Needs | Files and the lab image: device tree compiler, Python. No radio. Part B needs a board with an SDIO module and a serial console |
| Data | The boot logs in `samples/` are **synthetic**, and the board is fictitious |

## Goal

The ACME gateway gets a CYW43455 module on `usdhc1`. You write what it needs to work at first boot: a device tree
fragment, the image recipe, and the reading of the boot log that tells which step failed.

## Steps

### 1. Look at the board

`board/acme-wifi-gw.dts` is the base board. It gives you `usdhc1`, `gpio2`, and `osc_32k`. The schematic says:

| Module pin | Connected to | Note |
|---|---|---|
| VBAT, 3.3 V | regulator enabled by `gpio2` 6, active high | |
| VIO, 1.8 V | always on | |
| LPO | `osc_32k` | the sleep clock must run before the module starts |
| WL_REG_ON | `gpio2` 10 | enable pin: high = on |
| HOST_WAKE | `gpio2` 9 | level, active high |
| SDIO | `usdhc1`, 4 bits | soldered, no card detection |

### 2. Complete `start/wifi-sdio.dtso`

Write the power sequence and the SDIO function. The bindings, in the kernel tree under
`Documentation/devicetree/bindings/`:

- `mmc/mmc-pwrseq-simple.yaml`: the reset GPIO is asserted, power is applied, then it is de-asserted. An *enable* pin is
  therefore a reset that is **active low**.
- `mmc/mmc-controller-common.yaml`: `mmc-pwrseq`, `non-removable`, `keep-power-in-suspend`.
- `net/wireless/brcm,bcm4329-fmac.yaml`: chip and fallback `compatible`, `reg = <1>`, the `host-wake` interrupt.

### 3. Complete the image

`start/meta-acme-wifi/` is a Yocto layer for the *wrynose* release; `start/buildroot.fragment` is the same for Buildroot.

- **NVRAM.** `brcmfmac` requests `brcm/brcmfmac43455-sdio.<board>.txt` first, where `<board>` is the first `compatible`
  string of the device tree root, with `/` replaced by `-` (`brcmf_of_probe()` in `of.c`,
  `brcmf_fw_request_firmware()` in `firmware.c`). Then it tries the name without the board. Which name do you install,
  and why not the generic one?
- **Kernel.** Which drivers must be modules, and why?
- **Packages.** Firmware, NVRAM, regulatory database, module, daemon.

### 4. Read three boot logs

    python3 labs/L22-integrate-sdio-module/bootlog-check.py labs/L22-integrate-sdio-module/samples/boot-a.log

The parser walks the bring-up order and stops blaming after the first failure. Write the failing stage and the
corrective action for cases `a`, `b`, and `c` in `start/diagnosis.txt` (tab-separated).

### 5. Check

    labs/common/lab-run.sh L22 start        # your files
    labs/common/lab-run.sh L22              # the reference solution

## Expected result

The three faulty logs, as the parser reads them:

```
@RESULTS@
```

And the check:

```
@CHECK@
```

The results are in `build/labs/L22/`. `merged.dts` is the board with your fragment applied: read it, it is what the
kernel would see.

**What this proves, and what it does not.** The fragment compiles, merges, and has the properties the driver reads. The
solution was also validated once against the Linux 7.3.11 bindings with `dt-validate`, its Buildroot fragment was
resolved by `make olddefconfig` in Buildroot 2026.11, @YOCTO@. None of this
proves that a module powers up: only part B does.

## Boot log checklist

| Stage | Line to find | If it is missing |
|---|---|---|
| host | `mmc1: SDHCI controller on ...` | Node status, clocks, pin control |
| card | `mmc1: new high speed SDIO card at address ...` | Rails, 32 kHz clock, polarity of the enable pin, `mmc-pwrseq` |
| driver | `brcmf_fw_alloc_request: using ... for chip ...` | `compatible`, driver module in the image |
| firmware | `brcmf_c_preinit_dcmds: Firmware: ...` | Names under `/lib/firmware/brcm`, NVRAM included |
| clm | no `no clm_blob available` | `.clm_blob` file: without it, fewer channels |
| regdb | no `failed to load regulatory.db` | `regulatory.db` and its signature |
| link | `CTRL-EVENT-CONNECTED` in the journal | Daemon, credentials, country |

Old checklists end with `ADDRCONF(NETDEV_CHANGE): wlan0: link becomes ready`. In Linux 7.3 this is a debug message
(`net/ipv6/addrconf.c`), so a healthy board no longer prints it.

## Part B, on hardware

1. Port the fragment to your board. Validate it: `make CHECK_DTBS=y vendor/board.dtb` in the kernel tree.
2. Measure VBAT, LPO, WL_REG_ON, and SDIO CLK with an oscilloscope. Compare the order and the delays with the module data
   sheet, and correct `post-power-on-delay-ms`. The 200 ms of the solution is a placeholder.
3. Boot, then run `journalctl -b -o short-monotonic | bootlog-check.py --budget 10 -`.
4. Break one thing at a time (GPIO polarity, NVRAM name, `regulatory.db`) and compare with the synthetic logs.
5. Read `/sys/kernel/debug/mmc1/ios`: is the bus as fast and as wide as the schematic allows?

## Cleanup

Nothing to clean: the lab only writes to `build/labs/L22/`. On hardware, remove the test credentials from the board.

## Going further

- `brcmfmac` calls `of_get_mac_address()`, which also reads an NVMEM cell, yet the 7.3 binding of this chip rejects
  `nvmem-cells`. The solution uses `local-mac-address`, filled by the bootloader. What would it take to change the binding?
- Add `brcm,board-type` to share one NVRAM file between two boards.
- Rewrite the power-up for a combo module whose Bluetooth part shares the regulators.
