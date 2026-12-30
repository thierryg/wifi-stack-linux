# setup.sh - one AP with two stations, all authorized, one frame of traffic.
# Sourced by start/run.sh and solution/run.sh.
# shellcheck shell=sh
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
wifi_ap wpa2 wlan0 lab-objects 6
wifi_sta wpa2 wlan1 lab-objects
wifi_sta wpa2 wlan2 lab-objects
