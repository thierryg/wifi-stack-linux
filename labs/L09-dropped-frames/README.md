# L09. Explain dropped frames

**Goal.** Six kinds of faulty frames reach an access point. For each one, find the exact reason why mac80211 drops it.

**Duration.** 25 minutes. **Module.** 9.

## Needs

- Docker and the `wifi-course/lab:7.3` image
- `net/mac80211/drop.h` and `net/mac80211/rx.c` of Linux 7.3

::: security
`inject.py` sends malformed and unauthenticated frames. It refuses any interface that is not driven by `mac80211_hwsim`. Keep it that way.
:::

## Steps

Work in `start/`, then run your version in the VM as often as you like:

```sh
labs/common/lab-run.sh L09 start        # your version, then the check
labs/common/lab-run.sh L09              # the reference solution
labs/common/lab-run.sh L09 shell        # a shell in the VM, to explore
```

Results land in `build/labs/L09/`: `run.log` is the output of your script, `check.log` the verdict.

`setup.sh` connects a station to an access point with WPA3 and protected management frames. `inject.py FAULT` sends five copies of a faulty frame, for FAULT from `A` to `F`. Do not read it yet.

1. **Baseline.** Trace `skb:kfree_skb` for a few seconds without any fault. Even a healthy system drops frames: note which reason appears, so that you can ignore it later.
2. **Filter.** The low 16 bits of a reason are its number, and the bits above are the subsystem. mac80211 is subsystem 1, so its reasons start at 0x10000 (65536). Use the filter `reason >= 65536` to leave out frees in the IP stack.
3. **Record** each fault: `trace-cmd start -e skb:kfree_skb -f 'reason >= 65536'`, inject, wait a moment, stop, and save `trace-cmd show` to `$OUT/fault-LETTER.trace`.
4. **Decode.** The tracepoint prints mac80211 reasons as numbers. `drop-reasons.py` prints the table from the module's debug information:

   ```sh
   drgn --no-default-symbols \
       --extra-symbols "/usr/lib/modules/$(uname -r)/kernel/net/mac80211/mac80211.ko" \
       "$LAB/drop-reasons.py"
   ```

5. **Answer.** Write `$OUT/drops.tsv`: fault, number of dropped frames, and reason name (`RX_DROP_U_...`), separated by tabs. Then find the `return` statement in `rx.c` and say what kind of frame causes it.

## Expected result

One trace line of the reference run (reason 0x10002 is entry 2 of the list in `drop.h`):

```text
<idle>-0       [000] bNs2.    73.568363: kfree_skb: skbaddr=00000000f1c16fce rx_sk=0000000000000000 protocol=0 location=ieee80211_rx_handlers+0xb8a/0xba70 [mac80211] reason: 0x10002
```

and the baseline:

```text
baseline:
     34 0x10053
```

Your `drops.tsv` has one line for each of the six faults, with a count of 4 or 5. The answers are in `trainer.md`. The connection survives: at the end the station is still in state `COMPLETED`.

## Cleanup

Nothing to undo: the virtual machine disappears with its radios. Delete `build/labs/L09` if you want.

## Going further

- Compare with `iw dev wlan0 station dump`. How many of the 30 frames are in `rx drop misc`, and which fault is missing?
- Which of the six reasons should raise an alarm in a product? Which one is a normal event on a busy channel?
- Rewrite steps 2 to 4 as a bpftrace one-liner that counts by reason.

::: older
Linux 6.1 has no `drop.h`: every handler returns a generic `RX_DROP_UNUSABLE` or `RX_DROP_MONITOR`. The list is internal to mac80211 and may change in any release, so always decode with the table of the running kernel.
:::
