#!/bin/sh
# wifi-recon.sh -- reconnaissance sweep of nearby Wi-Fi networks with iw.
# Triggers a scan and prints an inventory: BSSID, channel/frequency, signal,
# SSID, security (WPA2/WPA3/OWE/open) and width. For authorized survey and
# asset inventory on networks you own or may assess. Read-only; it scans, it
# does not connect or inject.
#
# Usage: wifi-recon.sh [-i wlan0]
set -eu

IFACE=wlan0
while getopts "i:h" o; do
  case $o in
    i) IFACE=$OPTARG ;;
    h) sed -n '2,10p' "$0"; exit 0 ;;
    *) exit 2 ;;
  esac
done
command -v iw >/dev/null 2>&1 || { echo "iw not found (install iw)" >&2; exit 1; }

echo "# scanning on $IFACE  ($(date -u +%FT%TZ))" >&2
ip link set "$IFACE" up 2>/dev/null || true

iw dev "$IFACE" scan 2>/dev/null | awk '
  /^BSS / { if (bss!="") emit(); bss=$2; sub(/\(.*/,"",bss); ssid=""; sig=""; freq=""; ch=""; sec="open"; wpa=""; rsn="" }
  /signal:/ { sig=$2 }
  /freq:/ { freq=$2 }
  /DS Parameter set:/ { ch=$NF }
  /primary channel:/ { ch=$NF }
  /SSID:/ { $1=""; ssid=substr($0,2) }
  /RSN:/ { rsn=1 }
  /WPA:/ { wpa=1 }
  /Authentication suites:/ {
    if ($0 ~ /SAE/)      sec="WPA3-SAE"
    else if ($0 ~ /PSK/) sec=(rsn?"WPA2-PSK":"WPA")
    else if ($0 ~ /802.1X/) sec="802.1X"
    else if ($0 ~ /OWE/) sec="OWE"
  }
  END { if (bss!="") emit() }
  function emit() {
    if (sec=="open" && rsn) sec="WPA2"
    printf "%-17s ch%-4s %6s dBm  %-22s %s\n", bss, (ch==""?"?":ch), (sig==""?"?":sig), (ssid==""?"<hidden>":ssid), sec
  }' | sort -k4
echo "# tip: compare repeated runs for new BSSIDs on a known SSID (evil twin)." >&2
