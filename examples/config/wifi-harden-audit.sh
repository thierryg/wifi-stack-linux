#!/bin/sh
# wifi-harden-audit.sh - verify the Wi-Fi hardening checklist of Chapter 12 on
# the running system: sysctl values, module blacklists, rfkill, the regulatory
# domain, and the PMF/WPS posture of any hostapd/wpa_supplicant config found.
# Read-only: it checks, it never changes anything. Safe on a real host.
#
#   sh wifi-harden-audit.sh [client|home-ap|gateway-ap|hardened]
#
# The profile (default client) selects which forwarding expectation to apply;
# every other check is profile-independent. Exit status is the number of WARNs.
# SPDX-License-Identifier: BSD-3-Clause
set -u

profile=${1:-client}
warn=0
pass=0

# ck KEY EXPECTED WHY: compare a sysctl to an expected value.
ck() {
    _key=$1 _exp=$2 _why=$3
    _got=$(sysctl -n "$_key" 2>/dev/null)
    if [ -z "$_got" ]; then
        printf 'SKIP %-45s (not present)  - %s\n' "$_key" "$_why"
        return
    fi
    if [ "$_got" = "$_exp" ]; then
        printf 'PASS %-45s = %-6s - %s\n' "$_key" "$_got" "$_why"
        pass=$((pass + 1))
    else
        printf 'WARN %-45s = %-6s (want %s) - %s\n' "$_key" "$_got" "$_exp" "$_why"
        warn=$((warn + 1))
    fi
}

note() { printf '%s\n' "$*"; }

note "== Wi-Fi hardening audit (profile: $profile) =="

note
note "-- network-stack sysctls --"
case $profile in
    home-ap|gateway-ap)
        ck net.ipv4.ip_forward 1 "AP routes stations to the WAN"
        ck net.ipv4.conf.all.rp_filter 2 "loose RPF (asymmetric routing)" ;;
    *)
        ck net.ipv4.ip_forward 0 "a client is not a router"
        ck net.ipv4.conf.all.rp_filter 1 "strict reverse-path filtering" ;;
esac
ck net.ipv4.conf.all.accept_redirects 0 "reject rogue-AP ICMP redirects"
ck net.ipv4.conf.all.send_redirects 0 "do not emit redirects"
ck net.ipv6.conf.all.accept_redirects 0 "reject ND redirects"
ck net.ipv4.conf.all.accept_source_route 0 "no attacker-chosen routing"
ck net.ipv4.conf.all.arp_ignore 1 "answer ARP only for local addrs"
ck net.ipv4.conf.all.arp_announce 2 "do not leak other-iface addrs"
ck net.ipv4.icmp_echo_ignore_broadcasts 1 "ignore broadcast ping (smurf)"
ck net.ipv4.tcp_syncookies 1 "SYN flood resistance"
ck net.ipv4.conf.all.log_martians 1 "log spoofed packets (feeds WIDS)"
ck net.core.bpf_jit_harden 2 "eBPF JIT constant blinding"
if [ "$profile" = hardened ]; then
    ck net.ipv6.conf.all.disable_ipv6 1 "IPv6 off (kiosk, IPv4-only)"
fi

note
note "-- module hardening --"
if grep -rqsE '^install[[:space:]]+mac80211_hwsim[[:space:]]+/bin/(false|true)' \
        /etc/modprobe.d 2>/dev/null; then
    note "PASS mac80211_hwsim autoload disabled in /etc/modprobe.d"
    pass=$((pass + 1))
else
    note "WARN mac80211_hwsim not blacklisted (test driver)"
    warn=$((warn + 1))
fi
if grep -rqs '^blacklist' /etc/modprobe.d 2>/dev/null; then
    note "INFO blacklisted modules:"
    grep -rhsE '^blacklist' /etc/modprobe.d 2>/dev/null | sort -u | sed 's/^/     /'
else
    note "INFO no module blacklist found in /etc/modprobe.d"
fi

note
note "-- rfkill state --"
if command -v rfkill >/dev/null 2>&1; then
    rfkill list 2>/dev/null | sed 's/^/     /' || note "     (rfkill failed)"
else
    note "     rfkill not installed"
fi

note
note "-- regulatory domain --"
if command -v iw >/dev/null 2>&1; then
    _reg=$(iw reg get 2>/dev/null | sed -n 's/^country \([A-Z0-9]*\).*/\1/p' | head -n1)
    if [ -z "$_reg" ] || [ "$_reg" = 00 ]; then
        note "WARN regulatory domain is '$_reg' (world); set it with iw reg set <CC>"
        warn=$((warn + 1))
    else
        note "PASS regulatory domain = $_reg"
        pass=$((pass + 1))
    fi
else
    note "     iw not installed"
fi

note
note "-- daemon posture (hostapd / wpa_supplicant) --"
for cf in /etc/hostapd/hostapd.conf /etc/hostapd/*.conf; do
    [ -f "$cf" ] || continue
    note "   hostapd: $cf"
    if grep -qE '^[[:space:]]*ieee80211w=2' "$cf"; then
        note "     PASS ieee80211w=2 (PMF required)"; pass=$((pass + 1))
    else
        note "     WARN ieee80211w not required; set ieee80211w=2"; warn=$((warn + 1))
    fi
    if grep -qE '^[[:space:]]*wps_state=0' "$cf" ||
            ! grep -qE '^[[:space:]]*wps_state=' "$cf"; then
        note "     PASS WPS off"; pass=$((pass + 1))
    else
        note "     WARN WPS enabled; set wps_state=0"; warn=$((warn + 1))
    fi
    grep -qiE 'wpa_pairwise=.*TKIP|rsn_pairwise=.*TKIP' "$cf" &&
        { note "     WARN TKIP present; use CCMP/GCMP only"; warn=$((warn + 1)); }
done
for cf in /etc/wpa_supplicant/*.conf; do
    [ -f "$cf" ] || continue
    note "   wpa_supplicant: $cf"
    if grep -qE '^[[:space:]]*pmf=2' "$cf"; then
        note "     PASS pmf=2 (PMF required)"; pass=$((pass + 1))
    else
        note "     WARN pmf not required; set pmf=2 for WPA3-only"; warn=$((warn + 1))
    fi
    grep -qE '^[[:space:]]*mac_addr=' "$cf" &&
        note "     INFO MAC randomization configured (mac_addr set)"
done

note
note "== summary: $pass pass, $warn warn =="
exit "$warn"
