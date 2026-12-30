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
    ("cfg80211", r"(rdev_auth): .*auth type: (\d+)", "NL80211_CMD_AUTHENTICATE, type {1} (4 is SAE)"),
    # TODO 1: the other requests of the daemon (cfg80211 rdev_* events)
    # TODO 2: what cfg80211 reports back (cfg80211_* events)
    # TODO 3: the calls to the driver (mac80211 drv_* events), and every
    #         state change of drv_sta_state
    # TODO 4: the 4-way handshake and the CONNECTED event, in the daemon's log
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
    # TODO 5: the two clocks differ. Convert to the kernel's clock with offset.
    for line in open(path, encoding="utf-8", errors="replace"):
        found = re.match(r"(\d+\.\d+): (.*)", line)
        if found:
            yield float(found[1]), "wpas", found[2]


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
