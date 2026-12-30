# fault-2.sh - sourced by case.sh. Trainer only: reading this file spoils the lab.
# shellcheck shell=sh disable=SC2034
CAUSE=regulatory
TICKET="The device worked in the Paris office. In the new image the network is not even in the list."
CHANNEL=13
before_station() { iw reg set US; sleep 1; }
