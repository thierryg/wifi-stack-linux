# L10 trainer notes

**Timing.** 5 minutes for the test bed and the idle baseline, 10 to add the two loaded measurements and read the backlog, 5 for the conclusion, 5 for the discussion.

One run takes about two minutes in the simulated test bed on an idle host with KVM: building `aql_hwsim.ko` and three associations dominate it.

## Answers

The two lines to add to `start/run.sh` are the ones the solution runs:

```sh
measure aql-off 0
measure aql-on 1
```

and the conclusion, which the solution derives from `latency.tsv`:

```sh
awk -F '\t' '$2 == "aql-off" { a = $4 } $2 == "aql-on" { b = $4 }
    END { printf "simulated: ... %.0f ms without AQL and %.0f ms with it (ratio %.1f)...\n", a, b, a / b }' \
    "$OUT/latency.tsv" > "$OUT/conclusion.txt"
```

Keyed to `check.sh`, seven criteria:

| Criterion | What satisfies it |
|---|---|
| every row names its source | `measure.sh` writes `simulated` in column 1; on hardware it would write `measured` |
| reference latency without load | the `idle` row, already produced by `start/run.sh`, has a positive p50 |
| two settings, same source | the `aql-off` and `aql-on` rows, both `simulated`, both with a positive p95 |
| at least 20 replies behind each figure | three `ping-*.txt` files, 200 replies each (`ping -c 200` in `measure.sh`) |
| the two settings differ by 20% or more at p95 | AQL on cuts the near station's 95th percentile well below AQL off |
| pending airtime recorded for both settings | `measure.sh` snapshots `aql_pending` on every call, including idle, so three `total` lines exist |
| conclusion written, says where the data comes from | the word `simulated` (or `measured`) is in `conclusion.txt` |

Points worth a discussion:

- **Why the near station, and not the far one.** AQL does nothing for the loaded far station: its own backlog is the load. The win is for the near station, whose short frames would otherwise wait behind the far station's airtime in the shared driver queue. Measure the victim, not the cause.
- **The backlog does not disappear; it moves.** With the limits on, the pending airtime in `aql_pending` falls because mac80211 keeps the far station's frames in its own per-station queue, high in the chain, where FQ-CoDel can still drop or mark them. Off, they are committed to the driver, below the host's reach.
- **The numbers are simulated.** wmediumd models the medium; nothing contends for real airtime. The ordering of the two settings is correct and teachable; the absolute milliseconds are not a measurement of any device.

## Usual failures

| Symptom | Cause |
|---|---|
| "two settings differ by 20%" fails | Both measurements ran with the same `aql_enable`: check the second argument is `0` then `1`, not `0` twice |
| Only one or two `ping-*.txt` files | `measure` was called once; the check needs the idle call plus both loaded calls |
| `conclusion.txt` empty or missing | The awk ran before `latency.tsv` had the two loaded rows, or `$OUT` was not used |
| Pending airtime identical for both | `aql_hwsim.ko` did not load, so the AQL bit was never set and `aql_enable` had no effect; check `module-build.log` |
| Loss above zero under load | Expected a little at 9 dB; the check does not read loss, only that 20 replies carry a time |

## Going further

- **The deficit scheduler.** `stations-aql-on.txt` prints each station's `airtime` deficit per access category and the `aql` pending value. The far station runs a large negative deficit and waits many passes; the near station is back after one. Equal airtime is the result of this bookkeeping, not of a computed rate.
- **Lowering the limits.** Below the point where aggregates can still fill, throughput collapses while latency barely improves. That point depends on the device; in the simulated bed it depends on wmediumd's rate model, so read it as a shape, not a tuning value.
- **Weights.** A larger weight for the far station gives it more airtime per pass and makes the near station's pings worse, not better. Weights change shares; they do not bound what is in flight. Only AQL does that.
- **Pinging the far station.** AQL does not improve the far station's own latency: it is airtime-bound by its signal. AQL protects other stations from it.

The answers in `check.sh` are not hidden as digests here: the criteria are structural, about which files and columns exist, not about a secret value. `start/` passes two of the seven criteria: the source column and the idle baseline. The rest need the two loaded measurements and the conclusion.
