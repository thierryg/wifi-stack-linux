#!/usr/bin/env python3
"""timeline.py - merge kernel trace events and wpa_supplicant's log.

  timeline.py TRACE WPAS_LOG OFFSET > timeline.tsv

Columns: milliseconds since the first line, source, event, annotation.
SPDX-License-Identifier: BSD-3-Clause
"""
import re
import sys

# (source, pattern, annotation). The first rule that matches a line wins.
# {0} in an annotation is the first group of the pattern.
RULES = [
    ("wpas", r"wlan1: (State: \S+ -> \S+)", "supplicant state machine"),
    ("wpas", r"(SME: Trying to authenticate)", "BSS selected, SME starts"),
    ("wpas", r"(WPA: RX message 1 of 4-Way Handshake) from", "ANonce received"),
    ("wpas", r"(WPA: Sending EAPOL-Key 2/4)", "SNonce and MIC sent: proves knowledge of the PMK"),
    ("wpas", r"((?:WPA|RSN): RX message 3 of 4-Way Handshake) from", "AP proved the PMK too, and sent the GTK"),
    ("wpas", r"(WPA: Sending EAPOL-Key 4/4)", "last handshake frame"),
    ("wpas", r"(CTRL-EVENT-CONNECTED)", "reported to the network manager"),
    ("cfg80211", r"(rdev_scan): ", "NL80211_CMD_TRIGGER_SCAN reached the driver"),
    ("cfg80211", r"(cfg80211_scan_done): ", "NL80211_CMD_NEW_SCAN_RESULTS follows"),
    ("cfg80211", r"(rdev_auth): .*auth type: (\d+)", "NL80211_CMD_AUTHENTICATE, type {1} (4 is SAE)"),
    ("cfg80211", r"(cfg80211_rx_mlme_mgmt): ", "authentication frame passed to the daemon"),
    ("cfg80211", r"(rdev_assoc): ", "NL80211_CMD_ASSOCIATE"),
    ("cfg80211", r"(cfg80211_send_rx_assoc): ", "association response passed to the daemon"),
    ("cfg80211", r"(rdev_tx_control_port): ", "EAPOL sent over nl80211"),
    ("cfg80211", r"(cfg80211_rx_control_port): ", "EAPOL received, passed over nl80211"),
    ("cfg80211", r"(rdev_add_key): .*pairwise: true", "PTK from the daemon"),
    ("cfg80211", r"(rdev_add_key): .*pairwise: false", "GTK, IGTK or BIGTK from the daemon"),
    ("cfg80211", r"(rdev_change_station): .*set: (0x\w+)", "station flags set to {1}: 0x2 is AUTHORIZED"),
    ("mac80211", r"(drv_sta_state): .*(0->1)", "NOTEXIST to NONE: the AP exists as a station"),
    ("mac80211", r"(drv_sta_state): .*(1->2)", "NONE to AUTH"),
    ("mac80211", r"(drv_sta_state): .*(2->3)", "AUTH to ASSOC"),
    ("mac80211", r"(drv_sta_state): .*(3->4)", "ASSOC to AUTHORIZED: the port is open"),
    ("mac80211", r"(drv_mgd_prepare_tx): ", "driver told to stay on channel for the reply"),
    ("mac80211", r"(drv_assign_vif_chanctx): ", "interface bound to a channel"),
    ("mac80211", r"(drv_set_key): ", "key offered to the driver"),
]


def matches(source, text):
    for rule_source, pattern, note in RULES:
        found = rule_source == source and re.search(pattern, text)
        if found:
            groups = found.groups()
            event = groups[0]
            if source == "mac80211" and event == "drv_sta_state":
                event += " " + groups[1]
            return event, note.format(*groups)
    return None


def kernel_lines(path):
    """task-pid [cpu] seconds: event: details"""
    for line in open(path, encoding="utf-8", errors="replace"):
        found = re.match(r"\s*\S.*?\[\d+\].*?(\d+\.\d+): +(\w+: .*)", line)
        if found:
            text = found[2]
            source = "mac80211" if re.match(r"drv_|api_|wake_|stop_", text) else "cfg80211"
            yield float(found[1]), source, text


def daemon_lines(path, offset):
    """wall-clock seconds: message"""
    for line in open(path, encoding="utf-8", errors="replace"):
        found = re.match(r"(\d+\.\d+): (.*)", line)
        if found:
            yield float(found[1]) - offset, "wpas", found[2]


def main(trace, log, offset):
    lines = [*kernel_lines(trace), *daemon_lines(log, float(open(offset).read()))]
    events = []
    for when, source, text in sorted(lines):
        hit = matches(source, text)
        if hit:
            events.append((when, source, *hit))
    print("ms", "source", "event", "annotation", sep="\t")
    for when, source, event, note in events:
        print(f"{(when - events[0][0]) * 1000:.2f}", source, event, note, sep="\t")


main(*sys.argv[1:])
