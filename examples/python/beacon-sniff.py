#!/usr/bin/env python3
"""beacon-sniff.py -- monitor-mode 802.11 sniffer (Scapy).

Listens on a monitor interface and reports beacons (SSID, BSSID, channel,
security, signal) and -- as a live intrusion signal -- deauthentication and
disassociation frames with their reason codes. For authorized survey and
defense on networks you own. It only listens; it does not transmit.

Set up a monitor interface first:
    sudo iw dev wlan0 interface add mon0 type monitor
    sudo ip link set mon0 up && sudo iw dev mon0 set channel 6

    sudo python3 beacon-sniff.py -i mon0
"""
import argparse
from datetime import datetime, timezone

try:
    from scapy.all import (sniff, Dot11, Dot11Beacon, Dot11Elt, Dot11Deauth,
                           Dot11Disas, RadioTap)
except ImportError:
    raise SystemExit("scapy not found: pip install scapy")

seen = {}


def now():
    return datetime.now(timezone.utc).strftime("%H:%M:%S")


def security(pkt):
    # Walk the information elements for an RSN tag and its AKM suite.
    sec = "open"
    el = pkt.getlayer(Dot11Elt)
    while el:
        if el.ID == 48:  # RSN
            raw = bytes(el.info)
            if b"\x00\x0f\xac\x08" in raw:
                sec = "WPA3-SAE"
            elif b"\x00\x0f\xac\x12" in raw:
                sec = "OWE"
            elif b"\x00\x0f\xac\x01" in raw:
                sec = "802.1X"
            else:
                sec = "WPA2"
        elif el.ID == 221 and el.info.startswith(b"\x00\x50\xf2\x01") and sec == "open":
            sec = "WPA"
        el = el.payload.getlayer(Dot11Elt)
    return sec


def handle(pkt):
    if pkt.haslayer(Dot11Beacon):
        bssid = pkt[Dot11].addr2
        if bssid in seen:
            return
        ssid = ""
        el = pkt.getlayer(Dot11Elt)
        if el and el.ID == 0:
            ssid = el.info.decode(errors="replace") or "<hidden>"
        sig = getattr(pkt, "dBm_AntSignal", "?")
        seen[bssid] = ssid
        print(f"{now()}  BEACON   {bssid}  {security(pkt):<9}  {sig} dBm  {ssid}")
    elif pkt.haslayer(Dot11Deauth) or pkt.haslayer(Dot11Disas):
        d = pkt.getlayer(Dot11Deauth) or pkt.getlayer(Dot11Disas)
        kind = "DEAUTH" if pkt.haslayer(Dot11Deauth) else "DISASSOC"
        print(f"{now()}  {kind:<8} from={pkt.addr2} to={pkt.addr1} "
              f"reason={getattr(d, 'reason', '?')}   <= possible attack")


def main():
    ap = argparse.ArgumentParser(description="Monitor-mode 802.11 sniffer.")
    ap.add_argument("-i", "--iface", default="mon0", help="monitor interface")
    ap.add_argument("-c", "--count", type=int, default=0, help="stop after N frames (0=forever)")
    args = ap.parse_args()
    print(f"# sniffing on {args.iface} (Ctrl-C to stop)")
    try:
        sniff(iface=args.iface, prn=handle, store=False, count=args.count)
    except PermissionError:
        raise SystemExit("need root and a monitor interface")
    except OSError as e:
        raise SystemExit(f"cannot open {args.iface}: {e}")


if __name__ == "__main__":
    main()
