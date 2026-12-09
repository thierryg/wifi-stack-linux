#!/usr/bin/env python3
"""wifi-scan.py -- trigger a scan and print nearby networks, using `iw`.

Parses `iw dev <iface> scan` into a table of BSSID, channel, signal, SSID and
security (open/WPA2/WPA3-SAE/OWE/802.1X). Standard library only -- no netlink
bindings needed. Read-only reconnaissance; run on a host you control.

    sudo python3 wifi-scan.py -i wlan0
"""
import argparse
import re
import subprocess
import sys


def scan(iface):
    try:
        out = subprocess.run(["iw", "dev", iface, "scan"],
                             capture_output=True, text=True, check=True).stdout
    except FileNotFoundError:
        sys.exit("iw not found (install iw)")
    except subprocess.CalledProcessError as e:
        sys.exit(f"scan failed (need root / interface up?): {e.stderr.strip()}")

    nets, cur = [], None
    for line in out.splitlines():
        m = re.match(r"BSS ([0-9a-fA-F:]{17})", line)
        if m:
            if cur:
                nets.append(cur)
            cur = {"bssid": m.group(1).lower(), "ssid": "", "signal": None,
                   "chan": None, "sec": "open", "rsn": False, "wpa": False}
            continue
        if cur is None:
            continue
        s = line.strip()
        if s.startswith("signal:"):
            cur["signal"] = s.split()[1]
        elif s.startswith("SSID:"):
            cur["ssid"] = s[5:].strip()
        elif s.startswith("DS Parameter set:") or s.startswith("* primary channel:"):
            cur["chan"] = s.split()[-1]
        elif s.startswith("RSN:"):
            cur["rsn"] = True
        elif s.startswith("WPA:"):
            cur["wpa"] = True
        elif "Authentication suites:" in s:
            if "SAE" in s:
                cur["sec"] = "WPA3-SAE"
            elif "OWE" in s:
                cur["sec"] = "OWE"
            elif "802.1X" in s or "IEEE 802.1X" in s:
                cur["sec"] = "802.1X"
            elif "PSK" in s:
                cur["sec"] = "WPA2-PSK" if cur["rsn"] else "WPA-PSK"
    if cur:
        nets.append(cur)
    return nets


def main():
    ap = argparse.ArgumentParser(description="Scan Wi-Fi networks via iw.")
    ap.add_argument("-i", "--iface", default="wlan0")
    args = ap.parse_args()
    nets = scan(args.iface)
    print(f"{'BSSID':<17} {'CH':>3} {'SIGNAL':>8}  {'SECURITY':<10} SSID")
    for n in sorted(nets, key=lambda x: float(x["signal"] or -999), reverse=True):
        sec = n["sec"]
        if sec == "open" and n["rsn"]:
            sec = "WPA2"
        print(f"{n['bssid']:<17} {str(n['chan'] or '?'):>3} "
              f"{str(n['signal'] or '?'):>8}  {sec:<10} {n['ssid'] or '<hidden>'}")


if __name__ == "__main__":
    main()
