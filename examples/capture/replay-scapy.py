#!/usr/bin/env python3
"""replay-scapy.py - re-inject 802.11 frames from a pcap onto a monitor iface.

Lab use only (mac80211_hwsim over a shared software medium): read a capture,
pick the management frames (beacons, probe, auth, assoc, deauth), strip the
received radiotap header and prepend a fresh minimal one, and re-send them with
scapy's sendp(). This is the (c) path of Chapter 20.2's replay section: rdpcap ->
select/edit -> sendp. It does NOT and cannot bit-exactly resume an encrypted
session - CCMP packet numbers and the sequence counter defeat naive replay
(Chapter 20.2); it re-emits individual frames for testing a stack or a WIDS.

Usage: replay-scapy.py PCAP IFACE [COUNT]

Run with python3 -I so the untrusted current directory is not on sys.path.
SPDX-License-Identifier: BSD-3-Clause
"""
import sys

from scapy.all import Dot11, RadioTap, rdpcap, sendp


def main():
    if len(sys.argv) < 3:
        print("usage: replay-scapy.py PCAP IFACE [COUNT]", file=sys.stderr)
        return 2
    pcap, iface = sys.argv[1], sys.argv[2]
    count = int(sys.argv[3]) if len(sys.argv) > 3 else 20

    pkts = rdpcap(pcap)
    # management frames only (type 0); rebuild with a clean TX radiotap header
    mgmt = [p for p in pkts if p.haslayer(Dot11) and p[Dot11].type == 0]
    sel = mgmt[:count]
    print(f"read {len(pkts)} frames, {len(mgmt)} management, replaying {len(sel)}")

    sent = 0
    for p in sel:
        frame = RadioTap() / p[Dot11]
        sendp(frame, iface=iface, verbose=0)
        sent += 1
    print(f"re-injected {sent} management frames on {iface}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
