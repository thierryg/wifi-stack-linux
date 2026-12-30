#!/usr/bin/env python3
"""wifi-watch.py - react to wpa_supplicant events through its control socket.

    wifi-watch.py IFACE --gateway ADDRESS --log FILE [--freqs 2412,2437]
                  [--ctrl-dir /run/wpa_supplicant]

Two sockets are used: one is attached and receives events only, the other
sends commands and reads their replies. Mixing both on one socket forces the
program to sort replies from events.

Reactions
  connected   check that the gateway answers, record the time without service
  roam        same check, and record the signal and the previous BSSID
  disconnect  scan the known frequencies only, instead of every channel

One JSON object is written per event. SIGTERM ends the program cleanly.
Standard library only. SPDX-License-Identifier: BSD-3-Clause
"""
import argparse
import json
import os
import re
import signal
import socket
import subprocess
import sys
import tempfile
import time


class Control:
    """One datagram socket connected to wpa_supplicant."""

    def __init__(self, path):
        # The daemon answers to the address of the sender, so the client
        # socket must be bound to a name of its own.
        self.dir = tempfile.mkdtemp(prefix="wifi-watch-")
        self.local = os.path.join(self.dir, "ctrl")
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
        self.sock.bind(self.local)
        self.sock.connect(path)

    def request(self, command, timeout=5):
        self.sock.settimeout(timeout)
        self.sock.send(command.encode())
        return self.sock.recv(65536).decode(errors="replace").strip()

    def event(self, timeout):
        self.sock.settimeout(timeout)
        text = self.sock.recv(65536).decode(errors="replace").strip()
        return re.sub(r"^<\d>", "", text)       # "<3>" is the message level

    def close(self):
        self.sock.close()
        os.unlink(self.local)
        os.rmdir(self.dir)


class Watcher:
    """Keeps the connection state and decides what each event means."""

    def __init__(self, control, options, log):
        self.control, self.options, self.log = control, options, log
        status = dict(line.split("=", 1) for line in
                      control.request("STATUS").splitlines() if "=" in line)
        self.bssid = status.get("bssid") \
            if status.get("wpa_state") == "COMPLETED" else None
        self.lost_at = None
        self.record("start", bssid=self.bssid)

    def record(self, event, **fields):
        line = {"time": round(time.monotonic(), 3), "event": event, **fields}
        print(json.dumps(line), file=self.log, flush=True)

    def gateway_answers(self):
        return subprocess.run(
            ["ping", "-c", "1", "-W", "2", "-I", self.options.iface,
             self.options.gateway],
            stdout=subprocess.DEVNULL, check=False).returncode == 0

    def signal_dbm(self):
        match = re.search(r"^RSSI=(-?\d+)", self.control.request("SIGNAL_POLL"),
                          re.MULTILINE)
        return int(match[1]) if match else None

    def handle(self, text):
        match = re.match(r"CTRL-EVENT-CONNECTED - Connection to (\S+)", text)
        if match:
            return self.connected(match[1])
        match = re.match(r"CTRL-EVENT-DISCONNECTED bssid=(\S+) reason=(\d+)", text)
        if match:
            return self.disconnected(match[1], int(match[2]),
                                     "locally_generated=1" in text)
        return None

    def connected(self, bssid):
        previous, self.bssid = self.bssid, bssid
        if previous and previous != bssid:
            self.record("roam", old=previous, bssid=bssid,
                        signal=self.signal_dbm(),
                        gateway=self.gateway_answers())
        elif not previous:
            outage = None if self.lost_at is None else \
                round(time.monotonic() - self.lost_at, 3)
            self.record("connected", bssid=bssid, outage=outage,
                        gateway=self.gateway_answers())
        self.lost_at = None                     # else: a rekey, nothing to do

    def disconnected(self, bssid, reason, local):
        if self.bssid is None:
            return                              # repeated event, already handled
        self.bssid, self.lost_at = None, time.monotonic()
        command = "SCAN freq=" + self.options.freqs
        self.record("disconnect", bssid=bssid, reason=reason, local=local,
                    action=command, reply=self.control.request(command))


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("iface")
    parser.add_argument("--gateway", required=True)
    parser.add_argument("--log", required=True)
    parser.add_argument("--freqs", default="2412,2437")
    parser.add_argument("--ctrl-dir", default="/run/wpa_supplicant")
    options = parser.parse_args()
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))

    path = os.path.join(options.ctrl_dir, options.iface)
    commands, events = Control(path), Control(path)
    try:
        if events.request("ATTACH") != "OK":
            sys.exit("wpa_supplicant refused ATTACH")
        with open(options.log, "w", encoding="utf-8") as log:
            watcher = Watcher(commands, options, log)
            while True:
                try:
                    watcher.handle(events.event(timeout=10))
                except socket.timeout:
                    # Silence is normal. A dead daemon is not: ask it.
                    if commands.request("PING") != "PONG":
                        sys.exit("wpa_supplicant does not answer")
    except (ConnectionError, FileNotFoundError, socket.timeout) as error:
        sys.exit(f"control socket lost: {error}")
    finally:
        events.close()
        commands.close()


if __name__ == "__main__":
    main()
