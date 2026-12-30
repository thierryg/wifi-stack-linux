# L02 trainer notes

**Timing.** 8 minutes for steps 1 to 3, 5 for steps 4 and 5, 2 to discuss the last four numbers. Learners who know the formula finish early: send them to the first extension.

## Usual failures

- HE symbol duration with a VHT guard interval (0.4 µs does not exist in HE).
- HT MCS 15 computed as two streams *and* MCS 15: apply modulo 8.
- `VHT 20 9 1` returned as 86.7. The kernel does the same: its table has the comment "not in the spec, but some devices use this". The bit count is 52 × 8 × 5/6 = 346.67, not an integer.
- FCS forgotten, or counted twice.

## Hand calculation behind the airtime criteria

- MPDU: 1500 + 8 (LLC/SNAP) + 26 (QoS header) + 16 (CCMP header and MIC) + 4 (FCS) = 1554 bytes.
- 54 Mbit/s: 216 bits per symbol. (16 + 12432 + 6) / 216 = 57.7, so 58 symbols: 20 + 232 = **252 µs**.
- ACK at 24 Mbit/s: 96 bits per symbol. (22 + 112) / 96 = 1.4, so 2 symbols: **28 µs**.
- One HE frame: 34 (DIFS) + 67.5 (mean backoff) + 64 + 16 (SIFS) + 32 (Block Ack) = 213.5 µs for 12,000 bits: **56.2 Mbit/s**.
- 64 HE frames: 49 symbols, 716.8 µs; exchange 866.3 µs for 768,000 bits: **886.5 Mbit/s**.

## Answers

- The integer test is necessary, not sufficient: 802.11 excludes a few more VHT combinations (for example 80 MHz, MCS 6, three streams), because of the number of encoders. Say so if somebody tests them.
- The model ignores collisions, retries, TXOP bursts, and the TCP acknowledgments of the other direction. Real goodput is lower.
- The aggregated and single-frame values are computed by this model. They are not published figures. The published part of the check is `expected.tsv`.

`start/` fails all eight criteria.
