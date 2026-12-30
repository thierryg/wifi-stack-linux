# L05. Walk live kernel objects with drgn

**Goal.** Read the running kernel's memory and print the tree of objects from `struct wiphy` down to `struct sta_info`.

**Duration.** 30 minutes. **Module.** 5.

## Needs

- Docker and the `wifi-course/lab:7.3` image. Its kernel and modules carry DWARF debug information.
- Python basics, and the object diagrams D08 and D09 of Module 5

## Steps

Work in `start/`, then run your version in the VM as often as you like:

```sh
labs/common/lab-run.sh L05 start        # your version, then the check
labs/common/lab-run.sh L05              # the reference solution
labs/common/lab-run.sh L05 shell        # a shell in the VM, to explore
```

Results land in `build/labs/L05/`: `run.log` is the output of your script, `check.log` the verdict.

drgn reads `vmlinux` (474 MB) through a shared file system: allow one to two minutes per run. To experiment faster, use the `shell` mode, source the lab's `setup.sh`, and run `sh $LAB/drgn.sh` without a script. You get a Python prompt with `prog` already defined.

`setup.sh` connects two stations, `wlan1` and `wlan2`, to the access point on `wlan0`. `start/tree.py` already lists the wiphys: `cfg80211_rdev_list` is a global list of `struct cfg80211_registered_device`, and each one embeds its `struct wiphy`.

1. **From public to private.** `wiphy.priv` is the start of the private area. mac80211 stores its `struct ieee80211_local` there. Cast it: `cast("struct ieee80211_local *", wiphy.priv)`. This is only valid if mac80211 owns the wiphy, that is, if `wiphy.privid` equals `mac80211_wiphy_privid`.
2. **Interfaces.** Walk `local.interfaces`. The elements are `struct ieee80211_sub_if_data`, linked through `list`. Print the name, `vif.type`, and `vif.addr`.
3. **Stations.** Walk `local.sta_list`. The elements are `struct sta_info`, linked through `list`. The list belongs to the device, so keep the stations whose `sdata` is the current interface. Print the address, `sta_state`, the cipher of `ptk[ptk_idx]`, and whether `fast_tx` is set.

Indent each level by two more spaces. The check looks for lines of this form:

```text
  IFNAME ieee80211_sub_if_data ADDRESS type=TYPE addr=MAC
    sta MAC sta_info ADDRESS state=STATE ptk=CIPHER fast_tx=yes|no
```

## Expected result

`build/labs/L05/tree.txt` (phy2 looks like phy1):

```text
phy1 struct wiphy 0xffff8880171d07a0 mlme=mac80211
  ieee80211_local 0xffff8880171d0fa0 driver_ops=mac80211_hwsim_ops
  wlan1 ieee80211_sub_if_data 0xffff888014634dc0 type=STATION addr=02:00:00:00:01:00
    sta 02:00:00:00:00:00 sta_info 0xffff8880137c4000 state=AUTHORIZED ptk=CCMP fast_tx=no
      flags AUTH|ASSOC|AUTHORIZED|INSERTED|RATE_CONTROL|USES_ENCRYPTION
  p2p-dev-wlan1 ieee80211_sub_if_data 0xffff88801b1e4000 type=P2P_DEVICE addr=42:00:00:00:01:00
phy0 struct wiphy 0xffff8880193f07a0 mlme=mac80211
  ieee80211_local 0xffff8880193f0fa0 driver_ops=mac80211_hwsim_ops
  wlan0 ieee80211_sub_if_data 0xffff88801480cdc0 type=AP addr=02:00:00:00:00:00
    sta 02:00:00:00:01:00 sta_info 0xffff888002ae0000 state=AUTHORIZED ptk=CCMP fast_tx=yes
      flags AUTH|ASSOC|AUTHORIZED|SHORT_PREAMBLE|INSERTED|RATE_CONTROL|USES_ENCRYPTION
    sta 02:00:00:00:02:00 sta_info 0xffff888014a40000 state=AUTHORIZED ptk=CCMP fast_tx=yes
      flags AUTH|ASSOC|AUTHORIZED|SHORT_PREAMBLE|INSERTED|RATE_CONTROL|USES_ENCRYPTION
```

Three things to notice:

- `ieee80211_local` starts 0x800 bytes after its `struct wiphy`: they are one allocation.
- The station on `wlan1` has one peer, the access point. For mac80211, an AP is a `sta_info` too.
- `fast_tx` is set on the access point only. Lab L08 shows the consequence.

## Cleanup

Nothing to undo: the virtual machine disappears with its radios. Delete `build/labs/L05` if you want.

drgn never writes to the kernel, so a wrong script cannot damage it.

## Going further

- Print the refcounts and SSIDs of `rdev.bss_list` (`struct cfg80211_internal_bss`).
- Print the backlog of each `struct txq_info` of a station (Module 8).
- The same script works on a crash dump: `drgn -c vmcore`. Why is that safer than the live kernel?
