#!/bin/sh
# modinfo-hwsim.sh - show the mac80211_hwsim module and its parameters.
# Runs in the lab VM (lab/wifi:7.3); needs no hardware. Read-only.
set -eu

echo "## modinfo mac80211_hwsim"
modinfo mac80211_hwsim 2>/dev/null ||
    echo "mac80211_hwsim not found (is the module built for this kernel?)"

echo
echo "## module parameters (name : description)"
# -F parm prints "name:description" lines only.
modinfo -F parm mac80211_hwsim 2>/dev/null || true

echo
echo "## dependency chain (mac80211_hwsim -> mac80211 -> cfg80211)"
modinfo -F depends mac80211_hwsim 2>/dev/null || true

echo
echo "## currently loaded wireless core modules"
lsmod | awk 'NR==1 || /mac80211|cfg80211|hwsim/'
