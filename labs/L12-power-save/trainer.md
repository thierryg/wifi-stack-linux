# L12 trainer notes

**Timing.** 3 minutes for the baseline off-measurements, 7 to enable power save and sweep the three DTIM periods, 5 for the wake-up report, 5 for the discussion of what is simulated and what is synthetic.

One run takes two to three minutes in the simulated test bed: each DTIM sweep restarts the AP and waits for the station to reconnect.

## Answers

The three TODO items, as the solution writes them:

- **TODO 1 and TODO 2.** Baselines off, then the sweep with power save on:

  ```sh
  iw dev wlan1 set power_save off
  l12_delay simulated unicast off 1
  l12_delay simulated broadcast off 1
  for dtim in 1 3 10; do
      [ "$dtim" = 1 ] || l12_ap "$dtim"
      iw dev wlan1 set power_save on
      [ "$dtim" != 1 ] || l12_delay simulated unicast on 1
      l12_delay simulated broadcast on "$dtim"
  done
  ```

- **TODO 3.** The report from the synthetic log:

  ```sh
  sh "$LAB/solution/wakeup-report.sh" "$LAB/data/wakeup-SYNTHETIC.log" > "$OUT/wakeup.tsv"
  ```

Keyed to `check.sh`, seven criteria:

| Criterion | What satisfies it |
|---|---|
| every delay row names its source: measured or simulated | `l12_delay` writes `simulated` in column 1 of `dtim.tsv` |
| power save delays unicast frames | median `unicast on 1` at least 1.5x `unicast off 1` |
| power save delays broadcast frames | median `broadcast on 1` at least 1.5x `broadcast off 1` |
| the delay grows with the DTIM period: 3 against 1 | median `broadcast on 3` at least 1.5x `broadcast on 1` |
| the delay grows with the DTIM period: 10 against 3 | median `broadcast on 10` at least 1.5x `broadcast on 3` |
| wake-up reasons: at least three different ones | column 3 of `wakeup.tsv` has three or more distinct reasons |
| the wake-up report says measured or synthetic | column 1 of `wakeup.tsv` is `synthetic` here, `measured` from a real capture |

Note the two source words. The delay rows must say `simulated`; the wake-up report must say `synthetic`. The check enforces different words for the two files, because the delay came from the simulated radio while the wake-up log was written by hand. Do not use `simulated` in `wakeup.tsv`.

The synthetic log yields five reasons, so the three-reason criterion passes with margin: `pattern index: 0`, `magic packet received`, `was disconnected`, `wakeup not due to WoWLAN`, and `GTK rekey failure`.

## Usual failures

| Symptom | Cause |
|---|---|
| A "delay grows" criterion fails | The DTIM period was not changed: `l12_ap 3` and `l12_ap 10` restart the AP; without them every row is DTIM 1 |
| `unicast on` not slower than `unicast off` | Power save was never enabled; `iw dev wlan1 set power_save on` before the on-measurements |
| A row has fewer than 10 frames | The protected-network trap: on a non-open network hwsim drops the DTIM group frames; the lab network is open for this reason |
| `wakeup.tsv` says `measured`, criterion still passes but wrong intent | The `# SYNTHETIC` comment was stripped from the log; keep the comment so the report is honest |
| Fewer than three reasons | Only the `* `-prefixed lines were kept; `wakeup not due to WoWLAN` has no `* ` and must be counted too |
| No power figure anywhere | Correct: the simulated radio draws no current. Say so; do not invent milliamps |

## Going further

- **Unicast against the DTIM.** Unicast delay is bounded by the next *beacon* (the TIM bit), not the next *DTIM*, so it does not grow with the DTIM period the way broadcast does. A longer DTIM delays group frames; it does not delay a buffered unicast frame.
- **Capture.** On a second radio you see the null data frame with PM set when the station sleeps, and the TIM bit set in the beacon before a buffered frame is released. This is the signature to confirm the delay is power save and not ASPM or a queue.
- **A real log.** `iw event -t` started before suspend, on a board with WoWLAN, produces a `measured` report through the same script. The script decides the source word from the log's comment, not from a flag.
- **The startup-script trade.** Removing power save removes the multicast delay your broadcast rows show, at the cost of idle current for the life of the product. Write down why the setting is there, and remove it when the cause is understood.

The answers in `check.sh` are structural, not hidden as digests: they test which rows and columns exist and that the medians grow, not a secret value. `start/run.sh` passes one of the seven criteria, the source column of its single `broadcast off 1` row. The rest need the unicast pair, the DTIM sweep, and the wake-up report.
