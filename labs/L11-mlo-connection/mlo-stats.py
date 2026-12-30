#!/usr/bin/env python3
"""mlo-stats.py IFACE - per-link station statistics over nl80211.

Sends NL80211_CMD_GET_STATION as a dump, with the request flag
NL80211_ATTR_STA_DUMP_LINK_STATS. The flag exists since Linux 7.3
(net/wireless/nl80211.c, nl80211_dump_station()). Without it, the kernel
returns only the totals of the multi-link station, which is what `iw` prints
when it does not know the flag.

Output: one tab-separated line per link, after a header line.
Standard library only. Values from include/uapi/linux/nl80211.h, Linux 7.3.
SPDX-License-Identifier: BSD-3-Clause
"""
import socket
import struct
import sys

NETLINK_GENERIC = 16
NLM_F_REQUEST, NLM_F_DUMP = 0x1, 0x300
NLMSG_ERROR, NLMSG_DONE = 2, 3
GENL_ID_CTRL, CTRL_CMD_GETFAMILY = 16, 3
CTRL_ATTR_FAMILY_ID, CTRL_ATTR_FAMILY_NAME = 1, 2

CMD_GET_STATION = 17
ATTR_IFINDEX, ATTR_MAC, ATTR_STA_INFO = 3, 6, 21
ATTR_MLO_LINKS, ATTR_MLO_LINK_ID, ATTR_STA_DUMP_LINK_STATS = 312, 313, 367
INFO = {"rx_bytes": (23, "<Q"), "rx_packets": (9, "<I"),
        "tx_bytes": (24, "<Q"), "tx_packets": (10, "<I"),
        "tx_failed": (12, "<I"), "signal_dbm": (7, "<b")}


def attr(kind, data=b""):
    size = 4 + len(data)
    return struct.pack("=HH", size, kind) + data + b"\0" * (-size % 4)


def attrs(data):
    """Return {type: payload}; the two flag bits of the type are masked."""
    found, pos = {}, 0
    while pos + 4 <= len(data):
        size, kind = struct.unpack_from("=HH", data, pos)
        if size < 4:
            break
        found[kind & 0x3FFF] = data[pos + 4:pos + size]
        pos += (size + 3) & ~3
    return found


def request(sock, family, command, payload, flags=0):
    """Send one request and yield the attributes of each reply."""
    body = struct.pack("=BBH", command, 1, 0) + payload
    sock.send(struct.pack("=IHHII", 16 + len(body), family,
                          NLM_F_REQUEST | flags, 1, 0) + body)
    while True:
        data, pos = sock.recv(65536), 0
        while pos + 16 <= len(data):
            size, kind = struct.unpack_from("=IH", data, pos)
            if kind == NLMSG_DONE:
                return
            if kind == NLMSG_ERROR:
                code = struct.unpack_from("=i", data, pos + 16)[0]
                raise OSError(-code, "nl80211 request refused")
            yield attrs(data[pos + 20:pos + size])
            if not flags & NLM_F_DUMP:
                return
            pos += (size + 3) & ~3


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    ifindex = socket.if_nametoindex(sys.argv[1])
    sock = socket.socket(socket.AF_NETLINK, socket.SOCK_RAW, NETLINK_GENERIC)
    sock.bind((0, 0))
    reply = next(request(sock, GENL_ID_CTRL, CTRL_CMD_GETFAMILY,
                         attr(CTRL_ATTR_FAMILY_NAME, b"nl80211\0")))
    family = struct.unpack("=H", reply[CTRL_ATTR_FAMILY_ID])[0]

    print("station", "link", "link_addr", *INFO, sep="\t")
    payload = (attr(ATTR_IFINDEX, struct.pack("=I", ifindex)) +
               attr(ATTR_STA_DUMP_LINK_STATS))
    for message in request(sock, family, CMD_GET_STATION, payload, NLM_F_DUMP):
        for link in attrs(message.get(ATTR_MLO_LINKS, b"")).values():
            link = attrs(link)
            info = attrs(link.get(ATTR_STA_INFO, b""))
            row = [struct.unpack(fmt, info[n])[0] if n in info else "-"
                   for n, fmt in INFO.values()]
            print(message[ATTR_MAC].hex(":"), link[ATTR_MLO_LINK_ID][0],
                  link[ATTR_MAC].hex(":"), *row, sep="\t")


if __name__ == "__main__":
    main()
