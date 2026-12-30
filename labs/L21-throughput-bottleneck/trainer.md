# L21 trainer notes

**Timing.** 5 minutes to plan the experiment, 10 for the first full run and reading `results.csv`, 15 to write `conclude.py` and rerun, 10 to interpret the five results and the confirmation step.

## Answers

Two files change in `start/`. The reference copies are in `solution/`.

**`plan.txt`** (criterion: every knob measured at least twice in every scenario): all five knobs and `repeat 3`.

```text
repeat 3
knob base
knob cpu
knob air
knob bus
knob window
```

`repeat 2` is the minimum the check accepts; three gives a usable median and spread. One round is an anecdote.

**`conclude.py`** (the per-scenario and hardware criteria): for each scenario, drop `base`, take the median of each knob, and compute `effect = max(median/base, base/median)`. The layer is the knob with the largest effect when it clears `MIN_EFFECT = 1.4` and leads the runner-up by `MIN_LEAD = 1.15`; otherwise `inconclusive`. Print `scenario<TAB>layer<TAB>evidence`. See `solution/conclude.py` for the exact form.

The scenarios and their limits:

| Scenario | `scenario.sh` sets | Limiting layer | Why |
|---|---|---|---|
| A | rate 24 Mbit/s at start | `air` | only the `air` knob (6 Mbit/s) changes the result; the link is already rate-bound |
| B | stand-in bus 6 Mbit/s | `bus` | the `bus` knob halves it to 3 Mbit/s; the radio is faster than the bus |
| C | 60 ms delay, 32K window | `window` | one window on a long-delay path caps throughput; four streams quadruple the data in flight |
| D | nothing special | `cpu` | one core left online and loaded with two busy loops starves the transfer |
| HW | synthetic `samples/hw-sdio.csv` | `bus` | the `bus` knob drops ~88 to ~46 Mbit/s (halved SDIO clock); the others barely move |

The check does not take the layer name on trust. For each scenario it reruns `sensitive()`, which reads your `results.csv`, takes the median of the named knob and of `base`, and requires `effect >= 1.4`. So `says` and `sensitive` must agree: a right name with raw numbers that do not support it still fails.

## Usual failures

- **`repeat 1`, or a missing knob.** `planned` fails at once: it wants two rounds of all five knobs in all four scenarios. This is the most common miss, straight from the delivered `start/plan.txt`.
- **`conclude.py` prints `inconclusive` everywhere.** The delivered stub does exactly that. It must actually compare each knob with the baseline.
- **Picking the knob with the lowest throughput instead of the largest effect.** On a scenario where two knobs both bite, use the ratio to base and the lead over the runner-up, not the absolute Mbit/s.
- **Forgetting the `HW` rows.** They are appended to `results.csv` by `bench.sh`, and the same `conclude.py` must label them. If you key only on scenarios A to D, the hardware criterion fails.
- **Chasing absolute numbers across runs.** The host drifts, so base moves between runs. The ratios are stable; report those.
- **Calling scenario C `air` or `bus`.** Those knobs barely move it. Only adding streams does, because the limit is the bandwidth-delay product of a single window, not a resource.

## Going further

- **More rounds.** Scenario B has both `air` (~0.55) and `bus` (~0.50) biting, so their spreads can overlap at `repeat 3`; more rounds separate them and let `MIN_LEAD` pick `bus` cleanly.
- **Scenario C.** Throughput of one TCP flow is bounded by `window / RTT`. With a 32K window and 60 ms, that ceiling is low; four flows carry four windows, so the aggregate rises while no rate or bus changed.
- **A latency column.** A ping during the transfer shows a queue: delay climbs under load while throughput holds. None of A to D is a pure queue scenario here, which is itself the lesson that throughput alone hides it.
- **Real hardware.** Swapping in real runs changes the numbers, not the code. That portability is the point of keeping the analysis separate from the measurement.

The check stores no digests; it recomputes every sensitivity from your `results.csv` and compares your `conclusion.tsv` line by line. As delivered, `start/` passes none of the criteria: `plan.txt` measures only the baseline once, and `conclude.py` answers `inconclusive` for every scenario.
