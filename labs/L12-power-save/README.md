# L12. Measure power save and wake-up

**Goal.** Measure the delay that power save adds to frames from the access point to a station, show that it grows with the DTIM period, and turn a log of wake-ups into a report that names each reason.

**Duration.** 20 minutes. **Module.** 13.

## Needs

- Docker and the `wifi-course/lab:7.3` image
- `net/mac80211/mlme.c` of Linux 7.3: `ieee80211_recalc_ps()`
- The lab's `oneway.py`, `testbed.sh`, `solution/wakeup-report.sh`, and `data/wakeup-SYNTHETIC.log`
- `iw dev wlan1 set power_save`, and the AP's `dtim_period`

This lab is marked HW: a current figure needs a real board, and Wake-on-WLAN needs a radio that implements it. hwsim has no WoWLAN at all, as `iw phy phy1 wowlan show` makes plain. The classroom path therefore does two things the simulated radio can do. It measures the *delay* power save adds, from the real mac80211 buffering and real beacon timing; these rows are labelled `simulated`. And it turns a *synthetic* wake-up log into a report; those rows are labelled `synthetic`. The two source words differ on purpose: a delay the simulated radio produced is not the same kind of thing as a wake-up log written by hand. Nothing here gives a power figure.

## Steps

Work in `start/`, then run your version in the VM as often as you like:

```sh
labs/common/lab-run.sh L12 start        # your version, then the check
labs/common/lab-run.sh L12              # the reference solution
labs/common/lab-run.sh L12 shell        # a shell in the VM, to explore
```

Results land in `build/labs/L12/`: `run.log` is the output of your script, `check.log` the verdict.

`testbed.sh`, already sourced, gives you two helpers. `l12_ap DTIM` starts the AP with that DTIM period and waits for the station to connect. `l12_delay SOURCE KIND POWER_SAVE DTIM` sends 20 datagrams from the AP to the station with `oneway.py` (unicast to the station, or broadcast to `10.12.0.255`), measures the one-way delay of each, and appends one row to `$OUT/dtim.tsv`: source, kind, power_save, dtim, frames, median_ms, max_ms. The network is open on purpose: hwsim sends the DTIM group frames from its beacon timer without the encryption step of its normal transmit path, so a protected station would drop them. `start/run.sh` already measures `broadcast off 1`.

1. **Unicast, off and on (TODO 2).** Measure `l12_delay simulated unicast off 1`, then, with power save on, `l12_delay simulated unicast on 1`. Enable power save with `iw dev wlan1 set power_save on` first. Off, a unicast frame goes out at once; on, it waits for the station to be awake.
2. **Broadcast across three DTIM periods (TODO 1).** With power save on, measure `l12_delay simulated broadcast on 1`. Then restart the AP with `l12_ap 3` and `l12_ap 10` and measure `broadcast on 3` and `broadcast on 10`. Group frames follow a DTIM beacon, so a larger period means a longer wait: the price of sleep, not a fault.
3. **See that hwsim has no WoWLAN.** Run `iw phy phy1 wowlan show`; it reports none. This is why the wake-up report cannot be measured here and is built from a log instead.
4. **Wake-up report (TODO 3).** Turn a wake-up log into `$OUT/wakeup.tsv`: source, time, reason, one line per wake-up. Use `solution/wakeup-report.sh` on `data/wakeup-SYNTHETIC.log`, or your own `iw event -t` capture. The log's `# SYNTHETIC` comment makes the script write `synthetic` in the source column; a real capture would give `measured`. The check wants at least three different reasons.

The check reads `$OUT/dtim.tsv` and `$OUT/wakeup.tsv`. Each delay figure needs at least 10 of the 20 datagrams to arrive. The medians must grow by half or more between each pair: unicast on over off, broadcast on over off, DTIM 3 over 1, DTIM 10 over 3.

## Expected result

`dtim.tsv` of the reference run (times in ms; your figures will move, the ordering will not):

```text
source	kind	power_save	dtim	frames	median_ms	max_ms
simulated	unicast	off	1	20	1.2	3.4
simulated	broadcast	off	1	20	1.5	4.1
simulated	unicast	on	1	20	48.0	102.0
simulated	broadcast	on	1	20	52.0	101.0
simulated	broadcast	on	3	20	160.0	305.0
simulated	broadcast	on	10	20	520.0	1020.0
```

`wakeup.tsv`, from the synthetic log:

```text
source	time	reason
synthetic	1798500000.000000	pattern index: 0
synthetic	1798500312.482113	magic packet received
synthetic	1798500918.057204	was disconnected
synthetic	1798501520.660871	wakeup not due to WoWLAN
synthetic	1798505140.318466	GTK rekey failure
```

With a DTIM period of 10 and a 100 TU beacon, a group frame can wait about a second: `520` ms at the median, `1020` ms at the worst. The exact answers are in `trainer.md`.

## Cleanup

Nothing to undo: the virtual machine disappears with its radios. Delete `build/labs/L12` if you want.

## Going further

- Add `unicast on 3` and `unicast on 10`. Does unicast delay grow with the DTIM period the way broadcast does? Explain the difference with the TIM against the DTIM.
- Capture on a second radio while you measure: confirm the station sends a null data frame with the PM bit set, and that the AP sets the TIM bit before a buffered frame.
- Write your own `iw event -t` log on a real board, start it before suspend, and feed it to `wakeup-report.sh`. The source column should then read `measured`.
- A product sets `power_save off` in a startup script to fix a latency complaint. Compute, from your broadcast rows, the multicast delay that choice removes, and argue what it costs in idle current.

::: older
No nl80211 command lets an application request a Target Wake Time agreement, in 6.1 or in 7.4: the firmware owns it and the host only relays it. So this lab cannot drive TWT, only legacy and dynamic power save. hwsim has never implemented WoWLAN across these kernels, which is why the wake-up side is synthetic rather than measured.
:::
