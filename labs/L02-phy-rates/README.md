# L02. Compute PHY rates and airtime

**Goal.** Compute the PHY rate of any HT, VHT, HE, or EHT combination, then the airtime of a frame exchange, and see why the two tell different stories.

**Duration.** 15 minutes. **Module.** 2.

## Needs

- Python 3.11 or later. The VM is only used to run the check.

## Steps

Work in `start/`, then run your version in the VM as often as you like:

```sh
labs/common/lab-run.sh L02 start        # your version, then the check
labs/common/lab-run.sh L02              # the reference solution
labs/common/lab-run.sh L02 shell        # a shell in the VM, to explore
```

Results land in `build/labs/L02/`: `run.log` is the output of your script, `check.log` the verdict.

Without the VM: `python3 labs/L02-phy-rates/start/phyrate.py rates labs/L02-phy-rates/cases.tsv`.

1. **Subcarriers.** Complete the `SUBCARRIERS` table for VHT, HE, and EHT.
2. **Bits per symbol.** Data subcarriers × coded bits per subcarrier × coding rate × streams, rounded down. Two exceptions:
   - HT has no separate stream count: MCS 8 to 15 mean two streams, and so on.
   - VHT leaves out the combinations whose bit count is not an integer. Raise `ValueError`; the program prints `invalid`.
3. **Rate.** Divide by the symbol duration: 3.2 µs plus the guard interval for HT and VHT, 12.8 µs plus the guard interval for HE and EHT. The result is in Mbit/s, because it is in bits per microsecond.
4. **Legacy OFDM duration.** 20 µs of preamble, then whole 4 µs symbols that carry 16 service bits, the frame, and 6 tail bits. This is the formula of `ieee80211_frame_duration()` in `net/mac80211/util.c`.
5. **HE duration.** Same idea, with the longer preamble and 13.6 µs symbols given in the comment.

Use `fractions.Fraction` for the arithmetic: binary floating point turns an exact symbol count into one symbol too many.

## Expected result

A few lines of `rates.tsv` (the last column is the rate), then `airtime.tsv`:

```text
HT	40	15	2	0.4	300.00
VHT	20	9	1	0.4	invalid
VHT	80	9	1	0.4	433.33
HE	160	11	1	0.8	1200.96
EHT	320	13	1	0.8	2882.35
[...]
legacy_6m_us	2096
legacy_54m_us	252
ack_24m_us	28
block_ack_24m_us	32
goodput_54m	30.2
he80_2ss_1_us	64.0
goodput_he80_2ss_1	56.2
he80_2ss_64_us	716.8
goodput_he80_2ss_64	886.5
```

`expected.tsv` holds the published values and their sources. The check accepts one unit in the last published digit, because the tables round differently: they give 600.5 where the exact value is 600.44.

Read the last four lines again. The HE link runs at 1201 Mbit/s. With one 1500-byte packet per exchange, only 56 Mbit/s of it is usable: contention, preamble, and acknowledgment take the rest. With 64 packets in one A-MPDU, the same link delivers 886 Mbit/s.

## Cleanup

Delete `build/labs/L02` if you want.

## Going further

- Plot goodput against the number of aggregated frames. Where does it reach 80% of its maximum?
- Compute the airtime of a 300-byte beacon at 1 Mbit/s (DSSS, 192 µs preamble), then the share of the channel that ten SSIDs with a 102.4 ms beacon interval consume.
- Compare with `cfg80211_calculate_bitrate()` in `net/wireless/util.c`. Why does its VHT table contain a rate for MCS 9 at 20 MHz with one stream?
