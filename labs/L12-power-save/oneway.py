#!/usr/bin/env python3
"""oneway.py - one-way delay of single datagrams, for lab L12.

    oneway.py recv PORT COUNT FILE        write one delay in ms per line
    oneway.py send ADDRESS PORT COUNT     one datagram every 0.5 to 0.9 s

The sender puts CLOCK_MONOTONIC in the datagram, so both ends must run on the
same kernel: two namespaces of the lab VM. The random gap avoids any alignment
with the beacons and leaves the station the time to go back to sleep.
Standard library only. SPDX-License-Identifier: BSD-3-Clause
"""
import random
import socket
import struct
import sys
import time


def recv(port, count, path):
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.bind(("", port))
    sock.settimeout(5)
    with open(path, "w", encoding="ascii") as out:
        try:
            for _ in range(count):
                sent = struct.unpack("=d", sock.recv(64))[0]
                print(f"{(time.monotonic() - sent) * 1000:.1f}", file=out, flush=True)
        except socket.timeout:
            pass                            # fewer lines than COUNT: lost frames


def send(address, port, count):
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    for _ in range(count):
        time.sleep(random.uniform(0.5, 0.9))
        sock.sendto(struct.pack("=d", time.monotonic()), (address, port))


if __name__ == "__main__":
    if sys.argv[1:2] == ["recv"] and len(sys.argv) == 5:
        recv(int(sys.argv[2]), int(sys.argv[3]), sys.argv[4])
    elif sys.argv[1:2] == ["send"] and len(sys.argv) == 5:
        send(sys.argv[2], int(sys.argv[3]), int(sys.argv[4]))
    else:
        sys.exit(__doc__)
