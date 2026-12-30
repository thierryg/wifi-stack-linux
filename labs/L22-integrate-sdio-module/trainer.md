# L22. Trainer notes

| Step | Minutes |
|---|---|
| Board and pins | 5 |
| Device tree fragment | 12 |
| Image recipe | 8 |
| Boot logs | 7 |
| Check and discussion | 3 |

The lab uses no radio, so it also runs outside the VM:
`LAB=labs/L22-integrate-sdio-module OUT=/tmp/l22 DT_INCLUDE=<kernel>/include sh $LAB/start/run.sh`.

## Usual failures

| Symptom | Cause |
|---|---|
| `Label or path osc_32k not found`, or `FDT_ERR_NOTFOUND` in `fdtoverlay` | Wrong label, or board compiled without `-@` |
| Criterion on the power sequence fails although the node is there | `GPIO_ACTIVE_HIGH` on `reset-gpios`: the learner copied the schematic. The module is then held off, exactly as in log `a` |
| Criterion on the NVRAM name fails | Generic name, `acme-wifi-gw` (the `model` or a guess), or the second `compatible` string |
| `CONFIG_BRCMFMAC=y` | Built in, the driver probes before the root file system is mounted, and does not find its firmware |
| Log `c` diagnosed as `clm` | The CLM blob is a warning; `regdb` is the failure. Ask which one changes the channels first |

## Answers

- **Why `GPIO_ACTIVE_LOW` for an active-high pin?** The property describes a *reset*. WL_REG_ON low means "in reset".
- **Why the board name in the NVRAM file?** One image often serves several boards. The generic name would give all of
  them the same power limits and front-end settings. The driver probe fails if both names are missing: the NVRAM item has
  no optional flag in `brcmf_sdio_prepare_fw_request()`, unlike the CLM blob.
- **Why modules?** `cfg80211` loads `regulatory.db`, and `brcmfmac` its firmware, from the root file system. The
  alternatives are an initramfs or `CONFIG_EXTRA_FIRMWARE`, which has license consequences.
- **a**: `card`. No answer on the bus: power, clock, or enable pin. Nothing that follows matters.
- **b**: `firmware`. Error -2 is `ENOENT`, on the *generic* name, because the board-specific requests fail silently
  (`firmware_request_nowarn()`). A learner who installs the generic file fixes the log but not the product.
- **c**: `regdb`. The link comes up, so nobody notices: the device stays in the world domain.

The logs are synthetic. If you own a board, replace them with recordings, and keep the header that says where they come from.
