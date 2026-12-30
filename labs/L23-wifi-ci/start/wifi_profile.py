#!/usr/bin/env python3
"""wifi_profile.py - the product code under test.

    wifi_profile.py station|ap PROFILE.json

Turns one JSON profile into a wpa_supplicant or hostapd configuration:
    {"ssid": "...", "security": "wpa2" | "wpa3", "secret": "...", "channel": 6}
SPDX-License-Identifier: BSD-3-Clause
"""
import json
import sys

AKM = {"wpa2": "WPA-PSK WPA-PSK-SHA256", "wpa3": "SAE"}


def policy(profile):
    """Key management, and PMF off by default: some old sensors reject it."""
    return AKM[profile["security"]], profile.get("pmf", 0)


def station(profile, ctrl="/run/wpa_supplicant"):
    akm, pmf = policy(profile)
    secret = "sae_password" if profile["security"] == "wpa3" else "psk"
    return f"""ctrl_interface={ctrl}
sae_pwe=1
network={{
    ssid="{profile['ssid']}"
    key_mgmt={akm}
    ieee80211w={pmf}
    {secret}="{profile['secret']}"
}}
"""


def access_point(profile, interface="wlan0", ctrl="/run/hostapd"):
    akm, pmf = policy(profile)
    secret = "sae_password" if profile["security"] == "wpa3" else "wpa_passphrase"
    return f"""interface={interface}
driver=nl80211
ctrl_interface={ctrl}
ssid={profile['ssid']}
hw_mode=g
channel={profile.get('channel', 6)}
ieee80211n=1
wpa=2
wpa_key_mgmt={akm}
rsn_pairwise=CCMP
ieee80211w={pmf}
sae_pwe=1
{secret}={profile['secret']}
"""


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in ("station", "ap"):
        sys.exit(__doc__)
    with open(sys.argv[2], encoding="utf-8") as f:
        data = json.load(f)
    print((station if sys.argv[1] == "station" else access_point)(data), end="")
