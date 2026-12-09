#!/bin/sh
# wifi-ids.sh -- a monitor-mode intrusion detector for Wi-Fi. It watches live
# 802.11 management frames on a monitor interface (via tcpdump) and alerts on
# attack signatures: deauthentication/disassociation floods, beacon/SSID
# floods, and authentication/association storms.
#
# For defending networks you own or are authorized to monitor. It only listens
# (a passive monitor interface); it does not transmit. Needs a monitor-capable
# adapter and root. Create the monitor interface first, e.g.:
#     iw dev wlan0 interface add mon0 type monitor && ip link set mon0 up
#     iw dev mon0 set channel 6        # or hop channels with a sweeper
#
# Usage: wifi-ids.sh [-i mon0] [-w SECONDS] [-d DEAUTH/win] [-b BEACONS/win]
#   -w window seconds (default 10)
#   -d deauth+disassoc per window that alert (default 10)
#   -b distinct new BSSIDs per window that alert (default 40)
# Each alert: ISO8601  SEVERITY  SIGNATURE  detail.  Pipe to: | logger -t wifi-ids
set -eu

IFACE=mon0; WIN=10; DTHR=10; BTHR=40
while getopts "i:w:d:b:h" o; do
  case $o in
    i) IFACE=$OPTARG ;; w) WIN=$OPTARG ;; d) DTHR=$OPTARG ;; b) BTHR=$OPTARG ;;
    h) sed -n '2,20p' "$0"; exit 0 ;; *) exit 2 ;;
  esac
done
command -v tcpdump >/dev/null 2>&1 || { echo "tcpdump not found" >&2; exit 1; }

alert() { sev=$1; sig=$2; shift 2; printf '%s  %-7s  %-22s  %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$sev" "$sig" "$*"; }

# tcpdump prints one line per management frame; -e gives addresses, -s0 full.
# We bucket by wall-clock second windows in awk and alert on rates.
stdbuf -oL tcpdump -l -e -i "$IFACE" -s0 \
  'type mgt and (subtype deauth or subtype disassoc or subtype beacon or subtype assoc-req or subtype auth)' 2>/dev/null \
| awk -v win="$WIN" -v dthr="$DTHR" -v bthr="$BTHR" '
  function now() { "date +%s" | getline t; close("date +%s"); return t }
  BEGIN { start=now(); deauth=0; assoc=0; auth=0; delete bssid }
  {
    t=now()
    if (t - start >= win) {
      nb=0; for (b in bssid) nb++
      if (deauth >= dthr) printf "%s  %-7s  %-22s  %s\n", strftime("%Y-%m-%dT%H:%M:%SZ"), "HIGH", "deauth-flood", deauth " deauth/disassoc in " win "s"
      if (nb     >= bthr)  printf "%s  %-7s  %-22s  %s\n", strftime("%Y-%m-%dT%H:%M:%SZ"), "MEDIUM", "beacon-flood", nb " distinct BSSIDs in " win "s"
      if (auth+assoc >= bthr) printf "%s  %-7s  %-22s  %s\n", strftime("%Y-%m-%dT%H:%M:%SZ"), "MEDIUM", "assoc-auth-flood", (auth+assoc) " auth/assoc in " win "s"
      start=t; deauth=0; assoc=0; auth=0; delete bssid
    }
    if ($0 ~ /Deauthentication|Disassociation/) deauth++
    else if ($0 ~ /Beacon/) { if (match($0,/BSSID:[0-9a-fA-F:]+/)) bssid[substr($0,RSTART+6,17)]=1 }
    else if ($0 ~ /Assoc Request/) assoc++
    else if ($0 ~ /Authentication/) auth++
  }'
