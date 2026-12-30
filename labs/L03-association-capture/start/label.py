#!/usr/bin/env python3
"""label.py CAPTURE - one line per frame: number, role, sender.

The frames are decoded by tshark; the labels come from the rules below.
SPDX-License-Identifier: BSD-3-Clause
"""
import subprocess
import sys

AP, STA = "02:00:00:00:00:00", "02:00:00:00:01:00"
NAMES = {AP: "AP", STA: "STA"}
FIELDS = ["frame.number", "wlan.fc.type_subtype", "wlan.ta", "wlan.ra",
          "wlan.fixed.auth.alg", "wlan.fixed.auth_seq", "wlan_rsna_eapol.keydes.key_info",
          "wlan_rsna_eapol.keydes.data_len"]
# type << 4 | subtype
SIMPLE = {0x08: "beacon"}   # TODO 1: the other management frames, and the ACK


def label(frame):
    kind = int(frame["wlan.fc.type_subtype"], 16)
    # TODO 2: an ACK has no transmitter address. Who sent it?
    sender = NAMES.get(frame["wlan.ta"], "unknown")
    role = SIMPLE.get(kind, "unknown")
    # TODO 3: authentication frames: sae-commit or sae-confirm
    # TODO 4: data frames: eapol-1 to eapol-4, from the key information field
    #         and the key data length, or data
    return role, sender


def main(capture):
    command = ["tshark", "-r", capture, "-T", "fields"]
    for field in FIELDS:
        command += ["-e", field]
    out = subprocess.run(command, check=True, text=True, stdout=subprocess.PIPE,
                         stderr=subprocess.DEVNULL).stdout
    for line in out.splitlines():
        frame = dict(zip(FIELDS, line.split("\t")))
        print(frame["frame.number"], *label(frame), sep="\t")


main(sys.argv[1])
