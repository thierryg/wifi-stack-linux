"""Behavior tests: real daemons and the real kernel, on simulated radios."""
import subprocess

import pytest

SECRET = "correct-horse-battery"


def profile(security, **changes):
    return {"ssid": f"ci-{security}", "security": security, "secret": SECRET, **changes}


@pytest.mark.parametrize("security, akm", [("wpa2", "WPA2-PSK-SHA256"), ("wpa3", "SAE")])
def test_connects_and_passes_traffic(pair, security, akm):
    pair.start_ap(profile(security))
    pair.start_station(profile(security))
    pair.wait_connected()
    assert pair.status()["key_mgmt"] == akm
    subprocess.run(["ping", "-c", "3", "-i", "0.3", "-W", "2", "10.23.0.1"], check=True)


def test_management_frames_are_protected(pair):
    """WPA3 requires PMF: check what was negotiated, not what was configured."""
    pair.start_ap(profile("wpa3"))
    pair.start_station(profile("wpa3"))
    pair.wait_connected()
    station = subprocess.run(["iw", "dev", "wlan1", "station", "dump"],
                             capture_output=True, text=True, check=True).stdout
    assert [line.split()[-1] for line in station.splitlines() if "MFP:" in line] == ["yes"]


def test_wrong_secret_is_refused(pair):
    pair.start_ap(profile("wpa3"))
    pair.start_station(profile("wpa3", secret="not-the-secret"))
    with pytest.raises(pytest.fail.Exception):
        pair.wait_connected(6)
