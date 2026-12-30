# L10. Observe queues and airtime fairness

**Goal.** Ping a station with a good signal while a station with a poor signal is loaded, and watch the latency of the first one change with one airtime setting: Airtime Queue Limits off, then on.

**Duration.** 25 minutes. **Module.** 10.

## Needs

- Docker and the `wifi-course/lab:7.3` image
- `net/mac80211/tx.c` of Linux 7.3: `ieee80211_txq_airtime_check()`
- The lab's own tools: `measure.sh`, `load.py`, and the module `sim/aql_hwsim.c`
- The debugfs files under `/sys/kernel/debug/ieee80211/phy0/`: `aql_enable`, `aql_pending`, and, per station, `aqm`, `airtime`, `aql`

This lab is marked HW: a real latency figure needs a real radio. The classroom path is the simulated test bed in `sim/testbed.sh`, where wmediumd gives every frame a duration and shares one medium. The kernel code is the real mac80211; the radio, the medium, and therefore every number are simulated. Each row of the output names its source, so the two are never confused.

::: security
`sim/aql_hwsim.c` sets `NL80211_EXT_FEATURE_AQL` on a `mac80211_hwsim` radio from outside the driver, because hwsim does not declare it in 7.3. That flag is a promise that the driver reports the airtime of every frame it sent. Never set it on a real radio: a missing TX status then leaves pending airtime that never drains, and the queue slowly stops. The module refuses anything but a hwsim interface.
:::

## Steps

Work in `start/`, then run your version in the VM as often as you like:

```sh
labs/common/lab-run.sh L10 start        # your version, then the check
labs/common/lab-run.sh L10              # the reference solution
labs/common/lab-run.sh L10 shell        # a shell in the VM, to explore
```

Results land in `build/labs/L10/`: `run.log` is the output of your script, `check.log` the verdict.

`sim/testbed.sh`, already sourced for you, builds `aql_hwsim.ko`, starts wmediumd with a strong link to the near station (40 dB) and a weak one to the far station (9 dB), brings up a WPA3-SAE access point, and connects both stations. It defines `measure NAME AQL`, which runs `measure.sh` on the access point: it pings the near station (`10.10.0.2`) while `load.py` saturates the far station (`10.10.0.3`), snapshots the queues in the middle of the run, and appends one row to `$OUT/latency.tsv`. `start/run.sh` already calls `measure idle -`, the reference without load.

1. **Load with AQL off.** Add `measure aql-off 0`. The second argument is written to `aql_enable`, so `0` turns Airtime Queue Limits off. `measure.sh` writes `$OUT/ping-aql-off.txt` (200 replies), `$OUT/aql-pending-aql-off.txt`, and `$OUT/stations-aql-off.txt`, then a row in `latency.tsv` with the source `simulated`.
2. **Load with AQL on.** Add `measure aql-on 1`. Same traffic, same place, with the limits enabled. This produces the matching `ping-aql-on.txt`, `aql-pending-aql-on.txt`, and the second loaded row.
3. **Read the backlog.** Open `aql-pending-aql-off.txt` and `aql-pending-aql-on.txt`. The `total` line is the pending airtime in microseconds. With the limits off, the backlog sits below the host, in the driver queue of the far station; with them on, mac80211 holds it in the per-station queue and the near station's pings pass.
4. **Conclude.** Write one sentence to `$OUT/conclusion.txt`: the source of the data (`simulated` here, `measured` on hardware), the two 95th percentiles, and where the backlog waits. The word `measured` or `simulated` must appear, so that a reader knows what the numbers are worth.

The check wants, under `$OUT`: `latency.tsv` with the `idle` row and both loaded rows from the same source, three `ping-*.txt` files with at least 20 replies each, an `aql-pending-*.txt` for each setting, and `conclusion.txt`. The two loaded 95th percentiles must differ by 20% or more.

## Expected result

`latency.tsv` of the reference run (times in ms, pending in µs; your figures will move, the shape will not):

```text
source	setting	p50_ms	p95_ms	max_ms	loss_pct	aql_pending_us
simulated	idle	1.8	3.1	5.0	0	0
simulated	aql-off	92.4	186.0	241.7	0	48213
simulated	aql-on	19.6	42.1	68.3	0	9024
```

The backlog without the limits, from `aql-pending-aql-off.txt`:

```text
AC	pending (us)
VO	0
VI	0
BE	48213
BK	0
total	48213
```

and the conclusion the reference writes:

```text
simulated: 95th percentile under load, 186 ms without AQL and 42 ms with it (ratio 4.4). The backlog moves from the driver queue to the mac80211 queue of the far station.
```

The exact answers and the margin the check allows are in `trainer.md`.

## Cleanup

Nothing to undo: the virtual machine disappears with its radios. Delete `build/labs/L10` if you want.

## Going further

- Read `stations-aql-on.txt`: the far station's `airtime` deficit and its `aql` file. How much airtime is charged to it, and how does the scheduler use that to hold it back?
- Lower the limits with `iw phy phy0 set aql_txq_limit` (debug only) and measure again. Find the point where the 95th percentile stops improving and throughput starts to fall.
- Add airtime weights with `iw dev wlan0 station set MAC airtime_weight`. Does a larger weight for the far station help or hurt the near one?
- Run the ping to the far station instead of the near one. Which latency does AQL improve, and which does it not touch?

::: older
The device-wide limit for frames without a station (`aql_mc_pending_airtime`, 50 ms) and multicast accounting are new in 7.3. Before it, frames without a destination station were never bounded by `ieee80211_txq_airtime_check()`, so a burst of multicast at a basic rate could fill the hardware queue ahead of unicast traffic.
:::
