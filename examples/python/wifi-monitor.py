#!/usr/bin/env python3
"""wifi-monitor.py -- passive Wi-Fi intrusion monitor at the scan layer.

Repeatedly scans with `iw` and compares each round against a learned baseline
of SSID -> {BSSID, security, channel}. It raises alerts for the signatures a
rogue-AP / evil-twin attack produces, without any monitor-mode hardware:

  * evil-twin        a known SSID appearing on a NEW BSSID
  * security-downgrade  a known SSID now advertising weaker security
  * channel-move     a known BSSID that jumped channel (possible spoof/CSA abuse)
  * ssid-flood       an implausible number of new SSIDs in one round

Read-only; it scans, it never connects or transmits. Run on a host you control.
Reuses the parser from wifi-scan.py.

    sudo python3 wifi-monitor.py -i wlan0 --interval 15
"""
import argparse
import time
from datetime import datetime, timezone

from importlib import import_module

# reuse the scan parser from the sibling example
scan = import_module("wifi_scan").scan if False else None
try:
    import wifi_scan  # if renamed with underscore
    scan = wifi_scan.scan
except ImportError:
    # fall back: import the hyphenated file by path
    import importlib.util
    import os
    _p = os.path.join(os.path.dirname(__file__), "wifi-scan.py")
    _spec = importlib.util.spec_from_file_location("wifi_scan", _p)
    _m = importlib.util.module_from_spec(_spec)
    _spec.loader.exec_module(_m)
    scan = _m.scan

SEC_RANK = {"open": 0, "OWE": 1, "WEP": 1, "WPA": 2, "WPA-PSK": 2,
            "WPA2": 3, "WPA2-PSK": 3, "802.1X": 3, "WPA3-SAE": 4}


def now():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def alert(sev, sig, detail):
    print(f"{now()}  {sev:<7}  {sig:<18}  {detail}", flush=True)


def main():
    ap = argparse.ArgumentParser(description="Evil-twin / downgrade monitor.")
    ap.add_argument("-i", "--iface", default="wlan0")
    ap.add_argument("--interval", type=int, default=15, help="seconds between scans")
    ap.add_argument("--flood", type=int, default=25, help="new SSIDs/round that alert")
    args = ap.parse_args()

    ssid_bssids = {}     # ssid -> set(bssid)
    ssid_sec = {}        # ssid -> best security seen
    bssid_chan = {}      # bssid -> channel
    first = True
    alert("INFO", "monitor-start", f"iface={args.iface} interval={args.interval}s")

    while True:
        nets = scan(args.iface)
        new_ssids = 0
        for n in nets:
            ssid, bssid = n["ssid"], n["bssid"]
            sec = n["sec"] if n["sec"] != "open" or not n["rsn"] else "WPA2"
            chan = n["chan"]
            if not ssid:
                continue

            known = ssid in ssid_bssids
            if not known:
                new_ssids += 1
                ssid_bssids[ssid] = set()
                ssid_sec[ssid] = sec

            if known and bssid not in ssid_bssids[ssid]:
                alert("HIGH", "evil-twin", f"SSID {ssid!r} now on new BSSID {bssid} (ch {chan}, {sec})")
            ssid_bssids[ssid].add(bssid)

            if known and SEC_RANK.get(sec, 3) < SEC_RANK.get(ssid_sec[ssid], 3):
                alert("HIGH", "security-downgrade",
                      f"SSID {ssid!r} downgraded {ssid_sec[ssid]} -> {sec}")
            ssid_sec[ssid] = max(sec, ssid_sec[ssid], key=lambda s: SEC_RANK.get(s, 3))

            if bssid in bssid_chan and chan and bssid_chan[bssid] != chan:
                alert("MEDIUM", "channel-move",
                      f"BSSID {bssid} moved ch {bssid_chan[bssid]} -> {chan}")
            if chan:
                bssid_chan[bssid] = chan

        if not first and new_ssids >= args.flood:
            alert("MEDIUM", "ssid-flood", f"{new_ssids} new SSIDs in one round")
        first = False
        time.sleep(args.interval)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
