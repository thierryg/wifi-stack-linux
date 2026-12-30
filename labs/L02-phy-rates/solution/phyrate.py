#!/usr/bin/env python3
"""phyrate.py - PHY rates and airtime of 802.11 frames.

  phyrate.py rates CASES.tsv    one line per case, with the rate in Mbit/s
  phyrate.py airtime            durations and goodput of a few exchanges

SPDX-License-Identifier: BSD-3-Clause
"""
import math
import sys
from fractions import Fraction as F

# Data subcarriers per channel width (MHz); one full-width resource unit
SUBCARRIERS = {
    "HT": {20: 52, 40: 108},
    "VHT": {20: 52, 40: 108, 80: 234, 160: 468},
    "HE": {20: 234, 40: 468, 80: 980, 160: 1960},
    "EHT": {20: 234, 40: 468, 80: 980, 160: 1960, 320: 3920},
}
# Symbol without guard interval (us) and permitted guard intervals (us)
SYMBOL = {"HT": F("3.2"), "VHT": F("3.2"), "HE": F("12.8"), "EHT": F("12.8")}
GUARD = {"HT": ("0.4", "0.8"), "VHT": ("0.4", "0.8"),
         "HE": ("0.8", "1.6", "3.2"), "EHT": ("0.8", "1.6", "3.2")}
MAX_MCS = {"HT": 7, "VHT": 9, "HE": 11, "EHT": 13}
# MCS index -> (coded bits per subcarrier, coding rate)
MCS = [(1, F(1, 2)), (2, F(1, 2)), (2, F(3, 4)), (4, F(1, 2)), (4, F(3, 4)),
       (6, F(2, 3)), (6, F(3, 4)), (6, F(5, 6)), (8, F(3, 4)), (8, F(5, 6)),
       (10, F(3, 4)), (10, F(5, 6)), (12, F(3, 4)), (12, F(5, 6))]


def bits_per_symbol(gen, width, mcs, nss):
    """Data bits per OFDM symbol. Raises ValueError for undefined combinations."""
    if gen == "HT":                     # HT numbers the streams inside the MCS
        if mcs // 8 + 1 != nss:
            raise ValueError("HT MCS and stream count disagree")
        mcs %= 8
    if mcs > MAX_MCS[gen]:
        raise ValueError("no such MCS")
    coded, code_rate = MCS[mcs]
    bits = SUBCARRIERS[gen][width] * coded * code_rate * nss
    # VHT leaves out the combinations whose bit count is not an integer. This
    # test is necessary, not sufficient: a few others are excluded as well.
    if gen == "VHT" and bits.denominator != 1:
        raise ValueError("not an integer number of bits")
    return math.floor(bits)


def rate(gen, width, mcs, nss, gi):
    """PHY rate in Mbit/s (bits per microsecond)."""
    if gi not in GUARD[gen]:
        raise ValueError("guard interval not defined")
    return bits_per_symbol(gen, width, mcs, nss) / (SYMBOL[gen] + F(gi))


# --- airtime, 5 GHz -------------------------------------------------------------
SIFS, SLOT = 16, 9
DIFS = SIFS + 2 * SLOT
MEAN_BACKOFF = F(15, 2) * SLOT          # CWmin = 15: 7.5 slots on average
SERVICE_TAIL = 16 + 6                   # bits added around the PSDU


def legacy_duration(size, mbps):
    """Duration in us of a legacy OFDM frame of `size` bytes, FCS included."""
    return 20 + 4 * math.ceil(F(SERVICE_TAIL + 8 * size, 4 * mbps))


def he_duration(size, width, mcs, nss):
    """Duration in us of an HE SU PPDU, 0.8 us guard interval, 2x HE-LTF."""
    preamble = 20 + 4 + 8 + 4 + nss * (F("6.4") + F("0.8"))
    symbols = math.ceil(F(SERVICE_TAIL + 8 * size, bits_per_symbol("HE", width, mcs, nss)))
    return preamble + symbols * F("13.6")


def goodput(packets, data_us, response_us):
    """Mbit/s of 1500-byte IP packets for one exchange that carries `packets`."""
    return packets * 1500 * 8 / (DIFS + MEAN_BACKOFF + data_us + SIFS + response_us)


def airtime():
    mpdu = 1500 + 8 + 26 + 4 + 16       # LLC/SNAP, QoS header, FCS, CCMP: 1554
    subframe = 4 * math.ceil((4 + mpdu) / 4)    # A-MPDU delimiter, then padding
    ack = legacy_duration(14, 24)
    block_ack = legacy_duration(32, 24)         # compressed, 64-frame bitmap
    legacy = legacy_duration(mpdu, 54)
    print("legacy_6m_us", legacy_duration(mpdu, 6), sep="\t")
    print("legacy_54m_us", legacy, sep="\t")
    print("ack_24m_us", ack, sep="\t")
    print("block_ack_24m_us", block_ack, sep="\t")
    print("goodput_54m", f"{float(goodput(1, legacy, ack)):.1f}", sep="\t")
    for n in (1, 64):
        us = he_duration(n * subframe, 80, 11, 2)
        print(f"he80_2ss_{n}_us", f"{float(us):.1f}", sep="\t")
        print(f"goodput_he80_2ss_{n}", f"{float(goodput(n, us, block_ack)):.1f}", sep="\t")


def rates(path):
    for line in open(path, encoding="ascii"):
        if line.startswith("#"):
            continue
        gen, width, mcs, nss, gi = line.split()
        try:
            value = f"{float(rate(gen, int(width), int(mcs), int(nss), gi)):.2f}"
        except ValueError:
            value = "invalid"
        print(gen, width, mcs, nss, gi, value, sep="\t")


if __name__ == "__main__":
    if sys.argv[1:2] == ["rates"]:
        rates(sys.argv[2])
    elif sys.argv[1:] == ["airtime"]:
        airtime()
    else:
        sys.exit(__doc__)
