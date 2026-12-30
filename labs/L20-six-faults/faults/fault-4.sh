# fault-4.sh - sourced by case.sh. Trainer only: reading this file spoils the lab.
# shellcheck shell=sh disable=SC2034
CAUSE=rfkill
TICKET="Wi-Fi is dead since the last suspend. Reinstalling the driver did not help."
after_station() {
    for r in /sys/class/ieee80211/phy0/rfkill*; do rfkill block "$(cat "$r/index")"; done
    sleep 1
}
