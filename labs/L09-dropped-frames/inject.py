#!/usr/bin/env python3
"""inject.py FAULT - send one kind of faulty frame, five times, to the lab AP.

FAULT is A to F. Reading this file spoils the exercise: do it afterwards.

The frames exist to exercise the receive checks of the simulated radio. The
script refuses to run on anything other than mac80211_hwsim.
SPDX-License-Identifier: BSD-3-Clause
"""
import logging
import os
import sys

logging.getLogger("scapy").setLevel(logging.ERROR)
from scapy.all import (Dot11, Dot11CCMP, Dot11Deauth, LLC, SNAP, Raw,  # noqa: E402
                       RadioTap, rdpcap, sendp)

COPIES = 5
MONITOR = "mon0"


def fault(name):
    """The frames of one fault, sent in the name of the lab's station."""
    ap, sta = os.environ["LAB_AP"], os.environ["LAB_STA"]     # set by setup.sh
    data = {"type": 2, "subtype": 0, "addr1": ap, "addr3": ap}
    clear = LLC() / SNAP(code=0x0800) / Raw(b"\0" * 40)
    genuine = next(p[Dot11] for p in rdpcap("/tmp/genuine.pcap")
                   if p.haslayer(Dot11CCMP) and p.addr2 == sta and p.addr1 == ap)
    for i in range(COPIES):
        sequence = (100 + i) << 4
        if name == "A":     # the same retransmission again and again
            yield Dot11(FCfield="to-DS+retry", addr2=sta, SC=99 << 4, **data) / clear
        elif name == "B":   # data from a station that never associated
            yield Dot11(FCfield="to-DS", addr2="02:00:00:00:99:00", SC=sequence, **data) / clear
        elif name == "C":   # an old encrypted frame under a new sequence number
            frame = genuine.copy()
            frame.SC = sequence
            yield frame
        elif name == "D":   # a fresh packet number, but a payload nobody encrypted
            yield (Dot11(FCfield="to-DS+protected", addr2=sta, SC=sequence, **data)
                   / Raw(bytes([i, 0, 0, 0x20, 0, 0, 0xF0, 0])) / Raw(b"\xa5" * 48))
        elif name == "E":   # a deauthentication without protection
            yield (Dot11(type=0, subtype=12, addr1=ap, addr2=sta, addr3=ap, SC=sequence)
                   / Dot11Deauth(reason=3))
        elif name == "F":   # clear text from an associated station
            yield Dot11(FCfield="to-DS", addr2=sta, SC=sequence, **data) / clear


def main():
    if len(sys.argv) != 2 or sys.argv[1] not in "ABCDEF":
        sys.exit(__doc__)
    driver = os.path.basename(os.path.realpath(f"/sys/class/net/{MONITOR}/device/driver"))
    if driver != "mac80211_hwsim":
        sys.exit(f"{MONITOR} is driven by {driver}: simulated radios only")
    # NOSEQ keeps our sequence number, NOACK avoids retries
    header = RadioTap(present="TXFlags", TXFlags="NOACK+NOSEQ")
    sendp([header / frame for frame in fault(sys.argv[1])], iface=MONITOR, inter=0.02, verbose=False)


main()
