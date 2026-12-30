---
module: 2
title: Radio and PHY for software engineers
part: I
minutes: 90
slides: 22
labs: L02
kernel: 7.3
---

## Which physical limits explain what the software does?

After this module you can:

- read a channel definition: primary, width, center, puncturing
- turn dBm, noise floor, and width into an expected signal-to-noise ratio
- compute a PHY rate by hand, and find the same number in the kernel
- explain why a 1.2 Gb/s link may deliver 55 Mb/s, and what fixes it

::: notes
This module contains the only physics of the course, and only the part that shapes software. Nothing here requires signal processing.

Two results matter for everything that follows. The first is that *width is not free*: doubling the channel width doubles the rate and costs 3 dB of margin. The second is that *time on the air is the real resource*: a small packet costs almost as much as a large one. Queues, aggregation, airtime fairness, and OFDMA (orthogonal frequency-division multiple access) all exist because of that second result.

Every number in the worked examples was computed, and the notes give the inputs, so participants can redo the arithmetic with other values. Lab L02 turns the same formulas into a small Python script.
:::

## Each band trades range for capacity

| Band | Spectrum | Use | Kernel name |
|---|---|---|---|
| Sub-1 GHz | 902-928 MHz (US) | sensors, long range (802.11ah) | `NL80211_BAND_S1GHZ` |
| 2.4 GHz | 2400-2484 MHz | range, IoT; crowded | `NL80211_BAND_2GHZ` |
| 5 GHz | 5150-5895 MHz | general use; radar rules | `NL80211_BAND_5GHZ` |
| 6 GHz | 5925-7125 MHz | wide channels, no legacy | `NL80211_BAND_6GHZ` |
| 60 GHz | 57-71 GHz | one room, very high rate | `NL80211_BAND_60GHZ` |

::: notes
Free-space loss grows with frequency. At equal distance, 5.5 GHz loses 7 dB more than 2.4 GHz, and 6.5 GHz loses another 1.5 dB. Walls add more, and the difference between bands is larger through concrete than through plasterboard.

The 2.4 GHz band also hosts Bluetooth, Zigbee, and microwave ovens, with 83 MHz to share. The 6 GHz band has up to 1200 MHz, and every device in it supports at least Wi-Fi 6, so no slow legacy preamble is needed. In exchange, the power rules are complex (Module 14).

The spectrum limits depend on the country. In Europe, the 6 GHz band stops at 6425 MHz.

`enum nl80211_band` also contains `NL80211_BAND_LC` for light communication, which the header calls a placeholder. In this enum, 60 GHz comes before 6 GHz: the order is historical. Never use the value as an index that has a physical meaning.
:::

## Channel numbers restart in every band

![I02. Channel map of the 2.4, 5, and 6 GHz bands](../illustrations/I02-channel-map.svg)

::: notes
A channel number means nothing without its band. Channel 1 exists at 2412 MHz and at 5955 MHz. For this reason nl80211 always uses frequencies, and so should your code and logs.

The formulas are in `ieee80211_channel_to_freq_khz()`:

- 2.4 GHz: 2407 + 5 n, except channel 14, at 2484 MHz
- 5 GHz: 5000 + 5 n
- 6 GHz: 5950 + 5 n, except channel 2, at 5935 MHz

Wide blocks have a fixed grid. A 80 MHz block at 5 GHz is centered on channel 42, 58, 106, and so on. You cannot place it freely. At 6 GHz, the 320 MHz blocks form two overlapping grids, called 320-1 and 320-2.

The radar rule (DFS, dynamic frequency selection) covers channels 52 to 144 in most countries. An access point must listen for one minute, or for ten minutes on the weather radar channels in Europe, before its first beacon. Exact limits come from the regulatory database, never from a constant in your program.
:::

## Primary channel, width, and center are three choices

- **Primary**: 20 MHz where beacons go and contention happens
- **Width**: 20, 40, 80, 160, or 320 MHz around it
- **Center**: which block of the grid contains the primary

```text
primary 36 (5180 MHz), width 80 MHz, center 5210 MHz
   | 36 P | 40 | 44 | 48 |         5170 ... 5250 MHz
```

A station that supports only 20 MHz still uses the primary channel

::: notes
The primary channel is the anchor. Beacons, probe responses, and most management frames use only these 20 MHz, at a basic rate, so that every station can read them.

Before it transmits on 80 MHz, a device contends on the primary and checks that the other parts have been idle for a short time. If a neighbor occupies one of them, the device sends a narrower frame or waits. So two overlapping networks should share the same primary channel. When they do, they see each other's frames and share time cleanly. With different primaries, each one is only noise to the other.

`iw dev wlan0 info` prints the three values, for example "channel 36 (5180 MHz), width: 80 MHz, center1: 5210 MHz".

A driver validates this triple with `cfg80211_chandef_valid()`, which refuses a center that does not match the primary. A wrong center is a common mistake in hand-written `hostapd.conf` files: the key is `vht_oper_centr_freq_seg0_idx`, and it takes a channel index, 42 here.
:::

## Puncturing keeps a wide channel around a busy hole

```c
/* net/wireless/chan.c, valid_puncturing_bitmap(), Linux 7.3, abridged */
	/* check if primary channel is punctured */
	if (punctured & (u16)BIT((primary_center - start_freq) / 20))
		return false;

	for (i = 0; i < per_bw_puncturing[idx].len; i++) {
		if (per_bw_puncturing[idx].valid_values[i] == punctured)
			return true;
	}
```

- One bit per 20 MHz, lowest frequency first; 1 means *not used*
- 80 MHz: 4 legal patterns; 160 MHz: 12; 320 MHz: 24

::: older
`punctured` joined `struct cfg80211_chan_def` in Linux 6.9.
:::

::: notes
Without puncturing, one busy 20 MHz piece reduces an 80 MHz channel to 40 MHz, or to 20 MHz. Wi-Fi 7 allows the hole to remain and the rest to be used: 60 MHz out of 80.

The set of patterns is a table, not a rule. In the source, the arrays `puncturing_values_80mhz`, `_160mhz`, and `_320mhz` list every legal value. The primary channel can never be punctured, since beacons need it.

An example: primary channel 36, width 80 MHz, and a radar or an incumbent on channel 40. The bitmap is `0x2`, bit 1. The value `0x6`, two holes, is not in the 80 MHz table, so cfg80211 refuses it.

Kernel 7.2 added two more fields next to it, `npca_chan` and `npca_punctured`, for the Wi-Fi 8 draft feature that uses another primary channel when the first one is busy.
:::

## Doubling the width costs 3 dB of margin

| Width | Thermal noise | Floor with a 7 dB noise figure |
|---|---|---|
| 20 MHz | -101 dBm | -94 dBm |
| 40 MHz | -98 dBm | -91 dBm |
| 80 MHz | -95 dBm | -88 dBm |
| 160 MHz | -92 dBm | -85 dBm |
| 320 MHz | -89 dBm | -82 dBm |

Noise (dBm) = -174 + 10 log10(width in Hz) + noise figure

::: notes
Three units come up constantly.

- *dBm* is a power relative to 1 mW: 0 dBm is 1 mW, 20 dBm is 100 mW, and -60 dBm is one nanowatt.
- *dB* is a ratio: +3 dB doubles the power, +10 dB multiplies it by ten.
- *SNR* (signal-to-noise ratio) is the signal in dBm minus the noise in dBm, so it is in dB.

A wider receiver collects more thermal noise, while the transmitter spreads the same total power. The table shows the result: each doubling raises the floor by 3 dB. A station at the edge of coverage may therefore be faster at 40 MHz than at 160 MHz, and rate control should discover it.

The 7 dB noise figure is an assumption about the receiver. Good parts do better. Interference from other networks adds to the floor and is usually larger than all of this. Measure it with `iw dev wlan0 survey dump`, when the driver reports noise.
:::

## A link budget predicts the rate before any test

Access point at 5500 MHz, 20 dBm EIRP, station at 10 m, 80 MHz

| Step | Value |
|---|---|
| Transmit power, antenna gain included | +20.0 dBm |
| Free-space loss, 10 m at 5500 MHz | -67.3 dB |
| Two light walls, 5 dB each (assumed) | -10.0 dB |
| Received power | **-57.3 dBm** |
| Noise floor, 80 MHz | -88.0 dBm |
| Signal-to-noise ratio | **30.7 dB** |

::: notes
Free-space loss in dB is 20 log10(distance in m) + 20 log10(frequency in MHz) - 27.55. For 10 m and 5500 MHz: 20.0 + 74.8 - 27.55 = 67.3 dB. EIRP is the effective isotropic radiated power, which includes the antenna gain.

About 31 dB is comfortable for 256-QAM, and marginal for 1024-QAM on many receivers. The exact threshold depends on the receiver, the number of antennas, and the multipath, so use the budget to detect an anomaly, not to promise a rate. If a station at this distance uses MCS 2, something is wrong.

The budget is not symmetric. A phone that transmits at 14 dBm gives the access point 6 dB less than it receives. "I see the network at full signal but cannot use it" is often this: the downlink closes, and the uplink does not. Raising the power of the access point makes it worse.

An enclosure, a badly placed antenna, or a missing coaxial connector easily costs 10 to 20 dB. On a new board, compare the measured value with the budget before you open the driver.
:::

## RSSI alone is a poor quality metric

- It is a *driver-reported* value, often uncalibrated, over the preamble only
- It says nothing about noise or interference
- It says nothing about the reverse direction
- It cannot show a busy channel

Better evidence, in this order:

1. achieved MCS and streams, each direction
2. retry and failure counters
3. channel busy time, from the survey
4. RSSI, per antenna chain

::: notes
RSSI (received signal strength indicator) is easy to read and easy to misread. A station at -45 dBm next to a microwave oven, or on a channel that a neighbor keeps 90% busy, has an excellent RSSI and a bad connection.

The achieved rate is a better metric, because rate control has already tested the link and drawn a conclusion. `iw dev wlan0 station dump` shows the transmit and receive bitrates, `tx retries`, `tx failed`, and the signal of each chain. A large difference between chains, 10 dB or more, suggests a disconnected antenna.

`iw dev wlan0 survey dump` shows active, busy, receive, and transmit time for the channel. Busy time that is much larger than receive plus transmit means interference, or a neighbor on an overlapping channel. Not every driver fills these fields.

Read the values more than once. RSSI fades by several dB when a person moves, so a single sample is noise.
:::

## OFDM turns one fast channel into many slow ones

| | Legacy, HT, VHT | HE, EHT |
|---|---|---|
| Subcarrier spacing | 312.5 kHz | 78.125 kHz |
| Symbol, without guard | 3.2 µs | 12.8 µs |
| Guard interval | 0.8 or 0.4 µs | 0.8, 1.6, or 3.2 µs |
| Data subcarriers, 20 MHz | 48 (legacy), 52 | 234 |
| Data subcarriers, 80 MHz | 234 | 980 |
| Data subcarriers, 160 MHz | 468 | 1960 |
| Data subcarriers, 320 MHz | - | 3920 (EHT) |

::: notes
A radio signal reaches the receiver by several paths, and the reflections arrive late. If a symbol is short, the echo of one falls on the next. OFDM (orthogonal frequency-division multiplexing) avoids that by sending many slow symbols in parallel on narrow subcarriers.

The *guard interval* is the silence, in fact a repetition, that absorbs the echoes. An interval of 0.8 µs covers a path difference of about 240 m, which is enough indoors. Longer intervals serve outdoor links and uplink OFDMA, where stations are not perfectly synchronized.

Wi-Fi 6 made symbols four times longer with four times as many subcarriers. The guard interval then costs less in proportion: 0.8 out of 13.6 µs, instead of 0.8 out of 4.0 µs. This alone gives part of the gain of Wi-Fi 6.

Some subcarriers are not used for data: pilots track the phase, and guards protect the band edges. The table counts data subcarriers only, which is what the rate formula needs.
:::

## The MCS index names a modulation and a code rate

| MCS | Modulation | Code rate | Bits per subcarrier | 80 MHz, 1 stream |
|---|---|---|---|---|
| 0 | BPSK | 1/2 | 0.50 | 36.0 Mb/s |
| 4 | 16-QAM | 3/4 | 3.00 | 216.2 Mb/s |
| 7 | 64-QAM | 5/6 | 5.00 | 360.3 Mb/s |
| 9 | 256-QAM | 5/6 | 6.67 | 480.4 Mb/s |
| 11 | 1024-QAM (HE) | 5/6 | 8.33 | 600.5 Mb/s |
| 13 | 4096-QAM (EHT) | 5/6 | 10.00 | 720.6 Mb/s |

HE and EHT, guard interval 0.8 µs

::: notes
Each subcarrier carries one point of a constellation in each symbol. A 1024-QAM point encodes 10 bits. Error correction then spends part of them: with a code rate of 5/6, five bits out of six are useful. The MCS (modulation and coding scheme) index names the pair.

The gain shrinks at the top. From MCS 9 to MCS 11 the rate rises by 25%, but the receiver needs several dB more. 4096-QAM works only in the same room.

The numbering is not the same in every generation. In 802.11n, the index also encodes the number of streams, so HT MCS 15 is MCS 7 on two streams. From 802.11ac on, streams are separate. A log that says "MCS 9" is ambiguous unless it names the generation, and `struct rate_info` has a `flags` field for exactly that.

The Wi-Fi 8 draft adds intermediate steps. The kernel already accepts UHR MCS 17, 19, 20, and 23 in its rate tables.
:::

## More antennas add streams, diversity, or focus

- **Spatial streams**: independent data on the same subcarriers; needs antennas on *both* sides
- **Diversity**: several copies of one stream; adds range, not rate
- **Beamforming**: phases aligned toward one receiver, after a sounding exchange
- **MU-MIMO**: streams for several stations at once

Format of a rate line: `1200.9 MBit/s 80MHz HE-MCS 11 HE-NSS 2 HE-GI 0 HE-DCM 0`

::: notes
MIMO stands for multiple input, multiple output. An access point with four antennas and a phone with two can use two streams at most. The marketing figure of the access point assumes a peer that rarely exists.

Streams need the signal paths to differ, so reflections help. Two antennas in direct view of two antennas, with no reflection, may support one stream only.

Beamforming needs feedback. The access point sends a sounding frame, and the station answers with a compressed description of the channel. The exchange uses airtime and grows old in tens of milliseconds, so it pays for long transfers to stations that do not move.

MU-MIMO (multi-user MIMO) works downlink since 802.11ac and uplink since 802.11ax. It needs stations whose channels are different enough, and it is less common in practice than its presence on data sheets suggests.

The last line shows how `iw station dump` formats an HE rate; the values are those of the worked example, not a measurement. "HE-GI 0" is an enum value that means 0.8 µs, not zero.
:::

## OFDMA serves several stations in one transmission

![I03. OFDM and OFDMA resource grid](../illustrations/I03-ofdm-ofdma-grid.svg)

::: notes
OFDMA divides the subcarriers into *resource units* (RUs), and each station gets one. The smallest has 26 subcarriers, about 2 MHz. The sizes appear in the kernel as `enum nl80211_he_ru_alloc`: 26, 52, 106, 242, 484, 996, and 2x996.

The purpose is not a higher peak rate. The purpose is to pay the preamble and the contention once for several small packets. Voice, games, and sensors benefit. A single large download does not, and OFDMA may slow it down.

For the uplink, the access point must organize the stations, because their signals must arrive together. It sends a *trigger frame* (control frame, `IEEE80211_STYPE_TRIGGER`), which lists the stations, their RUs, the length, and the power to use. The stations answer one SIFS later, all at the same time. The scheduler becomes the access point, and no longer chance.

This scheduler runs in firmware. mac80211 passes capabilities and element contents, but no upstream code decides which station gets which RU. If uplink OFDMA behaves badly, the remedy is a firmware change, or a setting that disables it.
:::

## Seven PHY generations, seven capability structures

| Name in code | Standard | Peak rate | Capability |
|---|---|---|---|
| legacy | 802.11a/g | 54 Mb/s | `bitrates[]` |
| HT | 802.11n, Wi-Fi 4 | 600 Mb/s | `ht_cap` |
| VHT | 802.11ac, Wi-Fi 5 | 6.9 Gb/s | `vht_cap` |
| HE | 802.11ax, Wi-Fi 6 and 6E | 9.6 Gb/s | `he_cap` |
| EHT | 802.11be, Wi-Fi 7 | 23.1 Gb/s | `eht_cap` |
| UHR | 802.11bn draft, Wi-Fi 8 | same goal, better reliability | `uhr_cap` |
| S1G | 802.11ah, HaLow | sub-1 GHz | `s1g_cap` |

::: notes
Marketing names appear nowhere in the source, so learn the three-letter codes: high throughput, very high throughput, high efficiency, extremely high throughput, and ultra high reliability.

The peak rates assume eight streams (four for HT) and the widest channel. A phone with two streams gets a quarter or less.

The capability structures live in two places. HT, VHT, and S1G are per band, in `struct ieee80211_supported_band`. HE and later are per band *and per interface type*, in `struct ieee80211_sband_iftype_data`, because a device may support 320 MHz as a station and not as an access point. When a feature is missing from `iw phy`, check the section of the right interface type.

Each generation keeps the older ones. A Wi-Fi 7 frame starts with a legacy preamble, so that a device from 1999 knows how long to stay silent. The exception is 6 GHz, where nothing older than HE operates.
:::

## Worked example: a PHY rate by hand

Rate = data subcarriers x bits x code rate x streams / symbol time

HE, 80 MHz, MCS 11, two streams, guard interval 0.8 µs:

| Factor | Value |
|---|---|
| Data subcarriers | 980 |
| Bits per subcarrier (1024-QAM) | 10 |
| Code rate | 5/6 |
| Streams | 2 |
| Symbol + guard | 12.8 + 0.8 = 13.6 µs |
| **Rate** | 16333.3 bits / 13.6 µs = **1201.0 Mb/s** |

::: notes
Compute it step by step on the board. 980 x 10 = 9800 coded bits per symbol and per stream. Times 5/6 is 8166.7 useful bits. Times two streams is 16,333.3 bits per symbol. Divided by 13.6 µs, this gives 1201.0 Mb/s.

Then let participants vary one factor at a time:

- MCS 9 (8 bits): 960.8 Mb/s
- one stream: 600.5 Mb/s
- EHT, 320 MHz, MCS 13, two streams: 3920 x 12 x 5/6 x 2 / 13.6 = 5764.7 Mb/s
- legacy 54 Mb/s: 48 x 6 x 3/4 / 4.0 µs = 54 Mb/s
- HT, 20 MHz, MCS 7: 52 x 6 x 5/6 / 4.0 µs = 65 Mb/s

The last two use the older symbol: 3.2 µs plus 0.8 µs.

The bits per symbol are a rate of the PHY, before any overhead. Nothing in this formula knows about preambles, contention, or acknowledgments. The next slides add them.
:::

## The kernel does the same computation in integers

```c
/* net/wireless/util.c, cfg80211_calculate_bitrate_he(), Linux 7.3, abridged */
	u32 rates_996[3] =  { 480388888, 453700000, 408333333 };
	/* ... */
	/* now scale to the appropriate MCS */
	tmp = result;
	tmp *= SCALE;
	do_div(tmp, mcs_divisors[rate->mcs]);

	/* and take NSS, DCM into account */
	tmp *= rate->nss;
	do_div(tmp, 8);
	if (rate->he_dcm)
		do_div(tmp, 2);

	result = tmp;
	return result / 10000;
```

Result in units of 100 kb/s: 12009, printed as 1200.9 MBit/s

::: notes
The table entry is the rate for eight streams at MCS 11, in units of 10 b/s. There is one entry for each guard interval: 0.8, 1.6, and 3.2 µs. Divide by a per-MCS divisor, multiply by the number of streams, divide by eight.

For the example: 480,388,888 x 6144 / 6144, times 2, over 8 is 120,097,222. Divided by 10,000 this is 12009, or 1200.9 Mb/s. The hand result is 1200.98. The difference comes from rounding in the table and truncation, not from another formula.

This function is only for display and accounting. The hardware sends at the rate it was told, whatever this function returns. If `iw` prints an absurd rate, the cause is a driver that fills `struct rate_info` incorrectly, for example with a stream count of zero, and the kernel then prints a `WARN_ON_ONCE`.

Lab L02 asks participants to reproduce several of these values.
:::

## Most of the airtime carries no data

![I04. Airtime breakdown of one exchange](../illustrations/I04-airtime-breakdown.svg)

::: notes
The top bar is the lesson of the module. At 1201 Mb/s, one 1500-byte packet occupies a single OFDM symbol, 13.6 µs. The exchange around it takes 218.5 µs. The channel delivers 54.9 Mb/s, less than 5% of the PHY rate.

The fixed cost does not depend on the rate:

- *AIFS* (arbitration interframe space), silence before contention: 16 + 3 x 9 = 43 µs for best effort
- *backoff*, random; the mean is 7.5 slots of 9 µs, or 67.5 µs
- *preamble*, sent slowly so that all can decode it: 50.4 µs here
- *SIFS* (short interframe space), turnaround time: 16 µs
- *ACK*, sent at a legacy rate: 28 µs at 24 Mb/s

A faster PHY shrinks only the green part. The one real remedy is to send more data per exchange, which is the second bar.

The third bar shows the opposite case, a slow station. There the overhead is negligible and the data itself holds the channel for 2 ms.
:::

## Worked example: the airtime budget of an A-MPDU

| Packets of 1500 bytes | Symbols | Data (µs) | Total (µs) | Goodput | Efficiency |
|---|---|---|---|---|---|
| 1 | 1 | 13.6 | 218.5 | 54.9 Mb/s | 5% |
| 16 | 13 | 176.8 | 385.7 | 497.8 Mb/s | 41% |
| 64 | 49 | 666.4 | 875.3 | 877.4 Mb/s | 73% |
| 256 | 196 | 2665.6 | 2882.5 | 1065.7 Mb/s | 89% |

HE 80 MHz, MCS 11, two streams: 1201 Mb/s

::: notes
The inputs, for anyone who wants to check:

- One MPDU is 1500 + 8 (LLC/SNAP) + 26 (QoS header) + 8 (CCMP header) + 8 (MIC) + 4 (FCS) = 1554 bytes. With a 4-byte delimiter and padding it takes 1560 bytes in the A-MPDU.
- Symbols = ceil((16 + 8 x 1560 x n) / 16333). For n = 64: 798,736 / 16,333 = 48.9, so 49.
- Preamble: 8 + 8 + 4 + 4 + 8 + 4 µs, plus two training symbols of 7.2 µs = 50.4 µs.
- Block Ack at 24 Mb/s: 32 µs up to 64 packets, 40 µs for 256.
- Total for n = 64: 43 + 67.5 + 50.4 + 666.4 + 16 + 32 = 875.3 µs. Goodput: 64 x 12,000 bits / 875.3 µs = 877.4 Mb/s.

The model ignores packet extension, collisions, retries, and beacons. It also counts IP packets, so TCP loses a little more to headers and to its own ACK packets. A measured 700 to 800 Mb/s on such a link is a good result.

An aggregate of 256 packets needs 256 packets *waiting*. A sender with an empty queue cannot aggregate, whatever the hardware supports.
:::

## One slow station can take most of the channel

Two stations, one transmission each in turn:

| | Fast: 64 packets, 1201 Mb/s | Slow: 1 packet, 6 Mb/s |
|---|---|---|
| Airtime per turn | 875.3 µs | 2250.5 µs |
| Share of the channel | 28% | **72%** |
| Goodput, equal turns | 245.7 Mb/s | 3.8 Mb/s |
| Goodput, equal *airtime* | **438.7 Mb/s** | 2.7 Mb/s |

::: notes
The fast station alone would get 877 Mb/s. With the slow one, it gets 246 Mb/s, and the slow station receives almost nothing in exchange. This effect has been known since 802.11b as the *performance anomaly*. It comes from a rule that shares the *number* of transmissions, not their duration.

Equal airtime changes the picture. Each station gets half of the time. The fast one reaches 439 Mb/s, and the slow one falls from 3.8 to 2.7 Mb/s. Total capacity rises by 77%.

mac80211 implements this for the transmit direction, using the airtime that the driver reports (Module 10). It cannot control what the slow station sends.

The same arithmetic applies to beacons. A 300-byte beacon at 1 Mb/s takes 2.6 ms. Eight SSIDs with a beacon every 102.4 ms use 20% of the channel before any data. At 6 Mb/s they use 3.3%. That is why guides ask for few SSIDs and no 802.11b rates.
:::

## The kernel models a channel with five structures

![D03. Channel definition objects](../diagrams/D03-channel-definition.mmd)

::: notes
Start from `struct wiphy`, one per device. Its `bands[]` array has one pointer per band, or NULL when the band is not supported.

`struct ieee80211_supported_band` lists the channels and legacy rates, and carries the capabilities. The driver fills it before registration. Drivers usually copy it from a template for each device, because cfg80211 modifies the channel flags.

`struct ieee80211_channel` holds the frequency and the *current* rules: `flags`, `max_power`, `dfs_state`. The regulatory code rewrites these fields when the country changes. The `orig_` fields keep what the driver declared.

`struct cfg80211_chan_def` is what everybody passes around: a pointer to the primary channel, a width, one or two centers, and the punctured bitmap. Two chandefs on the same primary may still be incompatible, so compare them with `cfg80211_chandef_compatible()`, not with `==` on the channel.

`struct rate_info` describes one transmission, not a channel. Its `bw` can be narrower than the chandef, because rate control may reduce the width for one frame.
:::

## Source walk: chan.c, util.c, airtime.c

| Read | Question to answer |
|---|---|
| `ieee80211_channel_to_freq_khz()` | Why does the function need the band? |
| `puncturing_values_320mhz[]` in `chan.c` | Which pattern leaves the least spectrum? |
| `cfg80211_chandef_usable()` | Which flags forbid a width? |
| `mcs_divisors[]` in `util.c` | What is special about EHT MCS 14 and 15? |
| `ieee80211_calc_rx_airtime()` | Which overhead is counted, and which is not? |

::: notes
Allow fifteen minutes, in pairs. `net/wireless/chan.c` and `net/wireless/util.c` are good first files, since the functions are short and have few dependencies.

Hints for the trainer. For the third question, the flags are the `IEEE80211_CHAN_NO_*` family: `NO_80MHZ`, `NO_160MHZ`, `NO_320MHZ`, and so on, set by the regulatory code. For the fourth, both use BPSK at rate 1/2 with DCM, which sends each bit twice on distant subcarriers. MCS 14 also duplicates the content in frequency, so the divisor is large and the rate is a fraction of MCS 0.

For the last one, `net/mac80211/airtime.c` adds a preamble and an interframe space, but ignores contention: compare `ieee80211_calc_legacy_rate_duration()` with the worked example. mac80211 needs a comparable estimate for each station, not an exact duration.
:::

## Common mistakes

- Comparing the PHY rate with an `iperf3` result, and calling the difference a bug
- Using 160 MHz everywhere because the number is higher
- Logging a channel number without its band
- Judging a link by RSSI alone
- Raising the access point power to fix an uplink problem
- Testing throughput with one small-packet flow
- Keeping 1 Mb/s basic rates in 2026

::: notes
The first mistake generates the most support tickets. A useful rule: with aggregation and a clean channel, UDP goodput reaches 60% to 80% of the PHY rate. Under 50%, look for the cause, and start with the aggregate size. The rule follows from the budget table, and it assumes several dozen packets per aggregate.

Lab L02 follows this slide (15 minutes). Participants complete a Python script that computes PHY rates and airtime, and check it against given cases. A good extension is to add a beacon calculator, and to apply it to the networks visible from their own laptop.
:::

## Summary and review questions

Width buys rate and costs margin. Airtime is the budget, and aggregation is how to spend it well.

1. How much SNR is lost when the width goes from 20 to 80 MHz?
2. Compute the rate of HE, 40 MHz (468 subcarriers), MCS 7, one stream, 0.8 µs.
3. Which part of an exchange does a faster MCS shorten?
4. What does the bitmap `0x4` puncture in an 80 MHz channel?
5. Why are HE capabilities per interface type?
6. Which structure describes a channel in use, and which one a transmission?

::: notes
**Answers**

1. 6 dB, 3 dB for each of the two doublings.
2. 468 x 6 x 5/6 / 13.6 = 172.1 Mb/s.
3. Only the data symbols. AIFS, backoff, preamble, SIFS, and ACK keep their duration.
4. The third 20 MHz block, counting from the lowest frequency. It is legal if the primary channel is not that block.
5. A device may support different features as a station and as an access point.
6. `struct cfg80211_chan_def` describes the channel in use. `struct rate_info` describes one transmission.
:::
