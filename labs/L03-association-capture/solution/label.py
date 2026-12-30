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
# type << 4 | subtype, for the frames whose role needs nothing else
SIMPLE = {0x00: "assoc-request", 0x01: "assoc-response", 0x04: "probe-request",
          0x05: "probe-response", 0x08: "beacon", 0x0C: "deauth", 0x0D: "action",
          0x1D: "ack"}
# Bits of the EAPOL-Key information field
KEY_ACK, KEY_MIC = 1 << 7, 1 << 8


def eapol(info, data_len):
    """Which message of the 4-way handshake? The flags tell."""
    if info & KEY_ACK:                          # the AP asks for an answer
        return "eapol-3" if info & KEY_MIC else "eapol-1"
    # Messages 2 and 4 both carry a MIC, but only message 2 carries an RSNE
    return "eapol-2" if data_len else "eapol-4"


def label(frame):
    kind = int(frame["wlan.fc.type_subtype"], 16)
    # An ACK has a single address, the receiver's: in a two-party exchange the
    # sender is the other one. TA, not SA: the AP relays the station's group
    # frames, and then SA is the station but the AP is on the air.
    if kind == 0x1D:
        sender = "STA" if frame["wlan.ra"] == AP else "AP"
    else:
        sender = NAMES[frame["wlan.ta"]]
    if kind == 0x0B:                            # authentication
        algorithm, step = int(frame["wlan.fixed.auth.alg"]), int(frame["wlan.fixed.auth_seq"], 16)
        role = {1: "sae-commit", 2: "sae-confirm"}[step] if algorithm == 3 else "open-auth"
    elif kind >> 4 == 2:
        info = frame["wlan_rsna_eapol.keydes.key_info"]
        role = eapol(int(info, 16), int(frame["wlan_rsna_eapol.keydes.data_len"])) if info else "data"
    else:
        role = SIMPLE.get(kind, "unknown")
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
