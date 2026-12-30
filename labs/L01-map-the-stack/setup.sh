# setup.sh - the system to map: three radios, two of them in use.
# Sourced by start/run.sh and solution/run.sh.
# shellcheck shell=sh
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
wifi_ap wpa2 wlan0 lab-map 6
wifi_sta wpa2 wlan1 lab-map
