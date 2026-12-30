#!/usr/bin/env python3
"""bootlog-check.py - walk a kernel boot log through the Wi-Fi bring-up checklist.

    bootlog-check.py LOG [--budget SECONDS]
    journalctl -b -o short-monotonic | bootlog-check.py -

The journal is better than dmesg: it also holds the daemon's messages, which the
"link" stage needs. A FullMAC driver such as brcmfmac prints no "associated" line,
and "link becomes ready" is a debug message in Linux 7.3 (net/ipv6/addrconf.c).

One line per stage, in bring-up order:  STATE<TAB>stage<TAB>time<TAB>evidence.
STATE is PASS, WARN, FAIL, or SKIP (an earlier stage failed, so this one says
nothing). The last line names the first failing stage, which is where to look:
everything after it is a consequence. Exit status 0 only without a FAIL.

The patterns follow the format strings of Linux 7.3: drivers/mmc/host/sdhci.c,
drivers/mmc/core/{core,bus}.c, brcmfmac/{firmware,common}.c, net/wireless/reg.c.
Adapt the "driver" and "firmware" patterns for another chip.
SPDX-License-Identifier: BSD-3-Clause
"""
import argparse
import re
import sys

STAMP = re.compile(r"^(?:<\d+>)?\[\s*(\d+\.\d+)\]\s*(.*)$")

# stage, success pattern, failure pattern, what to check first
STAGES = [
    ("host", r"mmc\d+: SDHCI controller on ", None,
     "host controller: node status, clocks, pinctrl"),
    ("card", r"mmc\d+: new .*SDIO card at address",
     r"mmc\d+: Failed to initialize a non-removable card|"
     r"mmc\d+: error -?\d+ whilst initialising SDIO card",
     "power: rails, 32 kHz clock, enable pin polarity, mmc-pwrseq"),
    ("driver", r"brcmfmac: brcmf_fw_alloc_request: using \S+ for chip \S+",
     r"brcmfmac: .*Unknown chip",
     "driver: compatible string, brcmfmac module in the image"),
    ("firmware", r"brcmfmac: brcmf_c_preinit_dcmds: Firmware: ",
     r"Direct firmware load for brcm/\S+ failed with error|"
     r"brcmfmac: .*(?:firmware|dongle) .*(?:fail|trap)",
     "files: firmware and board NVRAM names under /lib/firmware/brcm"),
    ("clm", r"brcmfmac: brcmf_c_preinit_dcmds: Firmware: ", None,
     "channels: .clm_blob file next to the firmware"),
    ("regdb", r"cfg80211: Loaded X\.509 cert",
     r"cfg80211: (?:failed to load regulatory\.db|loaded regulatory\.db is malformed)",
     "regulatory: regulatory.db and .p7s in the image"),
    ("link", r"wlan\d+: CTRL-EVENT-CONNECTED|wlan\d+: associated", None,
     "network: daemon started, credentials, country code"),
]
SOFT = {"clm": r"no clm_blob available"}   # present -> WARN, works with less
INDEPENDENT = {"regdb"}                    # neither a consequence nor a cause of the others


def parse(stream):
    """Yield (time, text) for each line; comments and other text are ignored."""
    for line in stream:
        match = STAMP.match(line.rstrip("\n"))
        if match:
            yield float(match[1]), match[2]


def find(lines, pattern):
    if pattern:
        for when, text in lines:
            if re.search(pattern, text):
                return when, text
    return None


def main():
    ap = argparse.ArgumentParser(description="Wi-Fi bring-up checklist")
    ap.add_argument("log")
    ap.add_argument("--budget", type=float, default=0,
                    help="maximum seconds from boot to the link")
    args = ap.parse_args()
    with (sys.stdin if args.log == "-" else open(args.log, encoding="utf-8",
                                                 errors="replace")) as stream:
        lines = list(parse(stream))
    if not lines:
        sys.exit("no timestamped kernel line in this log")

    first = blocked = None
    for name, good, bad, hint in STAGES:
        hit, miss = find(lines, good), find(lines, bad)
        state, proof = "PASS", hit
        if blocked and name not in INDEPENDENT:
            state, proof = "SKIP", None
        elif miss or not hit:
            state, proof = "FAIL", miss
        elif name in SOFT and find(lines, SOFT[name]):
            state, proof = "WARN", find(lines, SOFT[name])
        if state == "PASS" and name == "link" and 0 < args.budget < hit[0]:
            state = "FAIL"
            hint = f"boot time: link after {hit[0]:.1f} s, budget {args.budget:.1f} s"
        if state == "FAIL":
            first = first or (name, hint)
            blocked = blocked or name not in INDEPENDENT
        when, text = proof or (None, "" if state == "SKIP" else "no matching line")
        print(state, name, "-" if when is None else f"{when:.3f}", text, sep="\t")
    if first:
        print(f"RESULT\t{first[0]}\t{first[1]}")
        sys.exit(1)
    print("RESULT\tnone\tall stages reached")


if __name__ == "__main__":
    main()
