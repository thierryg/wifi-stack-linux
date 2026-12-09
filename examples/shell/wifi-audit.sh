#!/bin/sh
# wifi-audit.sh -- audit the LOCAL Wi-Fi configuration against the hardening
# guidance of the handbook (Chapter 12). Read-only: it reports PASS/WARN/FAIL
# for each control and a score. Run on a host you administer.
#
# Usage: wifi-audit.sh [-i wlan0]
set -eu

IFACE=wlan0
while getopts "i:h" o; do
  case $o in i) IFACE=$OPTARG ;; h) sed -n '2,8p' "$0"; exit 0 ;; *) exit 2 ;; esac
done
pass=0; warn=0; fail=0
say() { case $1 in PASS) pass=$((pass+1)); c='[ PASS ]';; WARN) warn=$((warn+1)); c='[ WARN ]';; FAIL) fail=$((fail+1)); c='[ FAIL ]';; esac; shift; printf '%s %s\n' "$c" "$*"; }

echo "== Wi-Fi hardening audit ==  $(date -u +%FT%TZ)"; echo

# 1. radio present / needed
if rfkill list wifi 2>/dev/null | grep -qi 'Soft blocked: yes'; then
  say PASS "Wi-Fi radio is rfkill soft-blocked (disabled)"
elif ! ip link show "$IFACE" >/dev/null 2>&1; then
  say PASS "no $IFACE present"
else
  say WARN "Wi-Fi active on $IFACE -- ensure it is needed on this host"
fi

# 2. regulatory domain set
reg=$(iw reg get 2>/dev/null | awk -F': ' '/country/{print $1; exit}' | awk '{print $2}')
if [ -n "${reg:-}" ] && [ "$reg" != "00" ]; then say PASS "regulatory domain set ($reg)"
else say WARN "regulatory domain is world (00) -- set 'iw reg set <CC>'"; fi

# 3. MAC randomization (NetworkManager)
if command -v nmcli >/dev/null 2>&1; then
  if nmcli -f 802-11-wireless.cloned-mac-address con show 2>/dev/null | grep -qiE 'random|stable'; then
    say PASS "MAC randomization configured in NetworkManager"
  else say WARN "MAC randomization not set (cloned-mac-address=random)"; fi
fi

# 4. current association security
if command -v iw >/dev/null 2>&1 && iw dev "$IFACE" link 2>/dev/null | grep -q SSID; then
  if iw dev "$IFACE" link 2>/dev/null | grep -qi 'WPA3\|SAE'; then say PASS "associated with WPA3"
  else say WARN "associated network is not WPA3 (prefer WPA3+PMF where available)"; fi
fi

# 5. PMF in wpa_supplicant config
if ls /etc/wpa_supplicant/*.conf >/dev/null 2>&1; then
  if grep -qsE '^[[:space:]]*(pmf|ieee80211w)[[:space:]]*=[[:space:]]*2' /etc/wpa_supplicant/*.conf; then
    say PASS "PMF required (ieee80211w/pmf=2) in wpa_supplicant"
  else say WARN "PMF not required in wpa_supplicant config"; fi
fi

# 6. hostapd (if this host is an AP)
if [ -f /etc/hostapd/hostapd.conf ]; then
  H=/etc/hostapd/hostapd.conf
  if grep -qsE '^ieee80211w=2' "$H"; then say PASS "hostapd: PMF required"; else say WARN "hostapd: PMF not required (ieee80211w=2)"; fi
  if grep -qsE '^wps_state=0' "$H"; then say PASS "hostapd: WPS disabled"; else say FAIL "hostapd: WPS not disabled (wps_state=0)"; fi
  if grep -qsE '^wpa=2|sae' "$H"; then say PASS "hostapd: WPA2/WPA3"; else say WARN "hostapd: weak/unset wpa mode"; fi
fi

# 7. firmware freshness reminder
say PASS "reminder: keep kernel + linux-firmware patched (KRACK, FragAttacks, Kr00k)"

echo; printf 'result: %d pass, %d warn, %d fail\n' "$pass" "$warn" "$fail"
[ "$fail" -eq 0 ] || exit 1
