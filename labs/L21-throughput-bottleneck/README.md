# L21. Locate a throughput bottleneck

**Goal.** Four links are each slow for one reason: the air, the bus, the TCP window, or the CPU. Measure each one, then name the limiting layer with the numbers that prove it.

**Duration.** 40 minutes. **Module.** 22.

## Needs

- Docker and the `wifi-course/lab:7.3` image
- Two `mac80211_hwsim` radios, `wmediumd`, `iperf3`, `jq`, `tc` (netem)
- `samples/hw-sdio.csv`: a synthetic hardware data set, for the layer that the simulation cannot show

## Steps

Work in `start/`, then run your version in the VM as often as you like:

```sh
labs/common/lab-run.sh L21 start        # your version, then the check
labs/common/lab-run.sh L21              # the reference solution
labs/common/lab-run.sh L21 shell        # a shell in the VM, to explore
```

Results land in `build/labs/L21/`: `run.log` is the output of your script, `check.log` the verdict. `bench.sh` writes the raw runs to `results.csv` and your conclusion to `conclusion.tsv`; the check reads both.

This is a **simulated** link: `scenario.sh` runs the station on 5 GHz without HT, so `wmediumd` only accounts for the 802.11a rates, and a netem rate stands in for a bus such as SDIO or USB. The method is the one from Module 22, and it transfers to hardware unchanged; the hardware data set (`samples/hw-sdio.csv`) stands in for the one layer, the bus, that a simulation cannot reproduce. Measured or simulated, a conclusion is only as good as its baseline.

`scenario.sh` prepares four scenarios, A to D, each with one hidden bottleneck, and offers five knobs that change one resource and nothing else:

- `base` the path as it is
- `cpu` one core only (the rest taken offline), loaded with two busy loops
- `air` the station is held to the 6 Mbit/s rate
- `bus` half the stand-in bus capacity
- `window` four TCP connections, so four times the data in flight

You edit two files in `start/`.

1. **Plan the experiment.** Edit `start/plan.txt`. A baseline alone says how fast the link is, not what limits it. Turn every knob, and repeat enough times to tell a real change from noise:

   ```text
   repeat 3
   knob base
   knob cpu
   knob air
   knob bus
   knob window
   ```

   `bench.sh` runs every knob once per round, in each of the four scenarios, so a slow drift of the host hits them all alike. The check requires each knob measured at least twice in every scenario.

2. **Run and read.** `bench.sh` appends the synthetic hardware rows (`HW`) to `results.csv` after the four simulated scenarios. One run of the plan is one experiment; look at `results.csv` before you write any code.

3. **Draw the conclusion.** Complete `start/conclude.py`. For each scenario, compare every knob's median with the baseline median: `effect = median / base`, or its inverse when that is larger. The limiting layer is the knob with the largest effect, provided it clears the noise (at least 1.4) and clearly beats the runner-up. Otherwise the honest answer is `inconclusive`. Print one line per scenario: `scenario<TAB>layer<TAB>evidence`, with `layer` one of `cpu`, `air`, `bus`, `window`, or `inconclusive`. The same code must label the `HW` data set.

4. **Confirm by moving the bottleneck.** This is the step that turns an opinion into a result (Module 22): the knob you name must be the one that moves the throughput. The check recomputes the sensitivity from your raw runs, so a conclusion that the numbers do not support will fail even if the layer name is right.

## Expected result

The reference plan (`repeat 3`, all five knobs) over the four scenarios plus the hardware set, `conclusion.tsv`:

```text
A	air	base 10.8 Mbit/s; ratio to base: cpu 1.39, air 0.39, bus 0.97, window 0.95; air runs 4.2-4.2
B	bus	base 5.7 Mbit/s; ratio to base: cpu 0.99, air 1.01, bus 0.50, window 0.99; bus runs 2.9-2.9
C	window	base 2.8 Mbit/s; ratio to base: cpu 1.00, air 1.00, bus 1.00, window 3.74; window runs 10.4-10.4
D	cpu	base 274.1 Mbit/s; ratio to base: cpu 0.43, air 0.99, bus 1.02, window 0.86; cpu runs 116.5-124.7
HW	bus	base 88.1 Mbit/s; ratio to base: cpu 0.94, air 0.97, bus 0.52, window 1.02; bus runs 45.8-46.5
```

The exact Mbit/s depend on the host, so your absolute numbers differ; the ratios, and therefore the layer names, do not. Scenario A is limited by the air (it already runs at a low rate, and only `air` changes it), B by the stand-in bus, C by the TCP window on a long-delay path, D by the CPU, and the hardware set by its SDIO bus.

## Cleanup

Nothing to undo: the virtual machine disappears with its radios. Delete `build/labs/L21` if you want.

## Going further

- Raise `repeat` to 10 and compare the spread. How many rounds do you need before the `air` and `bus` effects in scenario B stop overlapping?
- Scenario C is the subtle one. Why does adding streams, not changing a rate, lift throughput? Relate it to the bandwidth-delay product and the 60 ms delay that `scenario.sh` sets.
- Add a `latency` column to `conclude.py` from a ping run during the transfer. A queue converts load into delay without lowering throughput; which scenario would show it?
- Replace `samples/hw-sdio.csv` with runs from a real module. Keep the same `conclude.py`: the point of the lab is that the analysis does not change when the radios become real.

::: older
The `iw dev wlan0 set bitrates` syntax and the survey fields that feed a busy-ratio calculation have grown over releases. On an older kernel, confirm which rate the station actually used (`iw dev wlan0 link`) rather than trusting that the bitrate mask took effect.
:::
