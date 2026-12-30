#!/usr/bin/env python3
"""load.py - constant UDP load for lab L10.

    load.py sink PORT                 receive and count, until SIGTERM
    load.py send HOST PORT MBIT SEC   send 1400-byte datagrams at MBIT Mb/s

Standard library only. SPDX-License-Identifier: BSD-3-Clause
"""
import signal
import socket
import sys
import time


def sink(port):
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.bind(("", port))
    count = 0
    try:
        while True:
            count += len(sock.recv(2048))
    finally:
        print(f"received {count} bytes")


def send(host, port, mbit, seconds):
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    # A large send buffer and no blocking: the sender must keep the queues of
    # mac80211 full, whatever the state of the radio. FORCE needs root.
    sock.setsockopt(socket.SOL_SOCKET, 33, 16 << 20)    # SO_SNDBUFFORCE
    payload, gap = bytes(1400), 1400 * 8 / (mbit * 1e6)
    start = due = time.monotonic()
    while due < start + seconds:
        try:
            sock.sendto(payload, socket.MSG_DONTWAIT, (host, port))
        except OSError:
            pass                            # a full queue is the point here
        due += gap
        time.sleep(max(0, due - time.monotonic()))


if __name__ == "__main__":
    if sys.argv[1:2] == ["sink"] and len(sys.argv) == 3:
        sink(int(sys.argv[2]))
    elif sys.argv[1:2] == ["send"] and len(sys.argv) == 6:
        send(sys.argv[2], int(sys.argv[3]), float(sys.argv[4]), float(sys.argv[5]))
    else:
        sys.exit(__doc__)
