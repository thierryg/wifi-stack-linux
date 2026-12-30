"""Fixtures: one simulated radio per role, a fresh pair of daemons per test.

The access point runs in the network namespace "ci-ap", so that a ping really
crosses the simulated medium. Logs of a failed test go to $CI_LOGS.
SPDX-License-Identifier: BSD-3-Clause
"""
import os
import pathlib
import shutil
import subprocess
import sys
import time

import pytest

sys.path.insert(0, str(pathlib.Path(__file__).parents[1]))
import wifi_profile  # noqa: E402

NS = "ci-ap"
LOGS = pathlib.Path(os.environ.get("CI_LOGS", "/tmp/ci-logs"))


def sh(*args, check=True):
    done = subprocess.run(args, capture_output=True, text=True, timeout=30)
    if check and done.returncode:
        raise RuntimeError(f"{' '.join(args)}: {done.stdout}{done.stderr}")
    return done.stdout


def wait(condition, seconds, what):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if condition():
            return
        time.sleep(0.2)
    pytest.fail(f"no {what} after {seconds} s")


class Pair:
    """An access point on phy0 and a station on wlan1."""

    def __init__(self, directory):
        self.dir, self.daemons = directory, []

    def _spawn(self, name, *command):
        log = open(self.dir / f"{name}.log", "w", encoding="utf-8")
        self.daemons.append(subprocess.Popen(command, stdout=log, stderr=log))

    def start_ap(self, profile):
        conf = self.dir / "hostapd.conf"
        conf.write_text(wifi_profile.access_point(profile))
        self._spawn("hostapd", "ip", "netns", "exec", NS, "hostapd", "-t", str(conf))
        wait(lambda: "state=ENABLED" in self.ap("status"), 20, "enabled access point")
        sh("ip", "-n", NS, "addr", "replace", "10.23.0.1/24", "dev", "wlan0")

    def start_station(self, profile):
        conf = self.dir / "wpa_supplicant.conf"
        conf.write_text(wifi_profile.station(profile))
        self._spawn("wpa_supplicant", "wpa_supplicant", "-t", "-i", "wlan1", "-c", str(conf))
        sh("ip", "addr", "replace", "10.23.0.2/24", "dev", "wlan1")

    def ap(self, *command):
        return sh("ip", "netns", "exec", NS, "hostapd_cli", "-i", "wlan0", *command, check=False)

    def station(self, *command):
        return sh("wpa_cli", "-i", "wlan1", *command, check=False)

    def status(self):
        return dict(line.split("=", 1) for line in self.station("status").splitlines()
                    if "=" in line)

    def connected(self):
        return self.status().get("wpa_state") == "COMPLETED"

    def wait_connected(self, seconds=25):
        wait(self.connected, seconds, "connection")

    def stop(self):
        for daemon in reversed(self.daemons):
            daemon.terminate()
            daemon.wait(10)
        sh("ip", "addr", "flush", "dev", "wlan1")


@pytest.fixture(scope="session", autouse=True)
def radios():
    if not pathlib.Path("/run/netns", NS).exists():
        sh("ip", "netns", "add", NS)
        sh("iw", "phy", "phy0", "set", "netns", "name", NS)


@pytest.hookimpl(hookwrapper=True)
def pytest_runtest_makereport(item):
    report = (yield).get_result()
    setattr(item, f"failed_{report.when}", report.failed)


@pytest.fixture
def pair(tmp_path, request):
    pair = Pair(tmp_path)
    yield pair
    pair.stop()
    if getattr(request.node, "failed_call", False):
        shutil.copytree(tmp_path, LOGS / request.node.name, dirs_exist_ok=True)
