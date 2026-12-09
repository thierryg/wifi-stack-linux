#!/bin/sh
# run.sh - Chapter 12 captures: enumerate every kernel-exposed Wi-Fi interface
# (procfs/sysfs/debugfs + the nl80211 surface), then apply and VERIFY the
# hardening profiles. Runs inside the lab VM only (never a host).
#
#   lab/vm.sh "sh /work/examples/config/run.sh"
#   (or: make lab EX=config)
#
# Sources lab/wifi-env.sh (virtual radios via mac80211_hwsim), brings up a
# hostapd AP (wlan0) and a wpa_supplicant station (wlan1) so the per-station
# debugfs, keys and /proc/net/wireless lines are populated, then writes
# results/config-*.txt. The sysctl changes happen inside the throw-away VM.
# SPDX-License-Identifier: BSD-3-Clause
set -u

WIFI_RADIOS=${WIFI_RADIOS:-3}
export WIFI_RADIOS
# shellcheck disable=SC1091
. /work/lab/wifi-env.sh

mkdir -p /work/results
cd /work || exit 1
CFG=/work/examples/config
# shellcheck disable=SC2086  # PHYS is a space-separated list we want to split
PHY=$(set -- $PHYS; echo "$1")

# Bring up an AP on wlan0 and a station on wlan1 (same software medium).
echo "[config] starting AP (wlan0) + station (wlan1), WPA2..." >&2
wifi_ap  wpa2 wlan0 lab-cfg 6   >/tmp/ap.log  2>&1
wifi_sta wpa2 wlan1 lab-cfg     >/tmp/sta.log 2>&1
STA=$(wpa_cli -i wlan1 status 2>/dev/null | sed -n 's/^bssid=//p' | head -n1)

# 1. procfs -----------------------------------------------------------------
{
    echo "### /proc/net/wireless (iwconfig-era per-link stats; the survivor)"
    run cat /proc/net/wireless
    echo
    echo "### /proc/net/dev - the Wi-Fi netdevs (byte/packet counters)"
    runs 'head -2 /proc/net/dev; grep -E "wlan|mon" /proc/net/dev'
    echo
    echo "### /proc/modules - the wireless modules (lsmod is a view of this)"
    runs 'grep -E "cfg80211|mac80211|hwsim|libarc4" /proc/modules'
    echo
    echo "### /proc/interrupts - a real driver has an IRQ line here;"
    echo "### mac80211_hwsim is virtual and has none (not reproducible on hwsim)"
    runs 'grep -iE "iwlwifi|ath|mt76|rtw|wlan|hwsim" /proc/interrupts || \
          echo "(no Wi-Fi IRQ: virtual radios raise no device interrupt)"'
    echo
    echo "### /proc/crypto - ciphers the data path uses (cross-ref Ch.9)"
    runs 'grep -iE "^name|^driver|^type" /proc/crypto | \
          grep -iE "ccm|gcm|aes" | sort -u | head -20'
    echo
    echo "### /proc/sys/net - the sysctl tree (sampled; see config-sysctl.txt)"
    runs 'ls /proc/sys/net/'
    runs 'sysctl net.ipv4.ip_forward net.ipv4.conf.all.rp_filter'
} > results/config-proc.txt 2>&1

# 2. sysfs ------------------------------------------------------------------
{
    echo "### /sys/class/ieee80211/$PHY/ - the wiphy object"
    run ls -l /sys/class/ieee80211/"$PHY"/
    echo
    for a in index name macaddress address_mask addresses; do
        [ -e "/sys/class/ieee80211/$PHY/$a" ] &&
            printf '%-14s %s\n' "$a" "$(cat /sys/class/ieee80211/"$PHY"/"$a")"
    done
    echo
    run sh -c "readlink -f /sys/class/ieee80211/$PHY/device"
    echo
    echo "### /sys/class/net/wlan0/ - a Wi-Fi netdev"
    run ls /sys/class/net/wlan0/
    runs 'for a in address type flags operstate mtu; do \
            printf "%-12s %s\n" "$a" "$(cat /sys/class/net/wlan0/$a)"; done'
    run sh -c "readlink /sys/class/net/wlan0/phy80211"
    echo
    echo "### runtime power management for the device behind the netdev"
    runs 'cat /sys/class/net/wlan0/device/power/control 2>/dev/null || \
          echo "(virtual device: no runtime PM; not reproducible on hwsim)"'
    echo
    echo "### /sys/class/rfkill/ - the soft/hard radio kill switches"
    runs 'for r in /sys/class/rfkill/rfkill*; do echo "== $r"; \
            for a in name type soft hard; do \
              printf "  %-6s %s\n" "$a" "$(cat $r/$a 2>/dev/null)"; done; done'
    echo
    echo "### /sys/module/*/parameters - driver/core module parameters"
    for m in mac80211_hwsim cfg80211 mac80211; do
        echo "== $m"
        for p in /sys/module/"$m"/parameters/*; do
            [ -e "$p" ] || continue
            printf '  %-28s %s\n' "${p##*/}" "$(cat "$p" 2>/dev/null)"
        done
    done
} > results/config-sysfs.txt 2>&1

# 3. debugfs ----------------------------------------------------------------
{
    dbg=/sys/kernel/debug/ieee80211/$PHY
    echo "### $dbg - the mac80211 per-wiphy tree (CONFIG_MAC80211_DEBUGFS)"
    run ls "$dbg"
    echo
    echo "### hwflags - the hardware/driver capability flags"
    run cat "$dbg"/hwflags
    echo
    echo "### a few scalar knobs (mirror the nl80211 thresholds, read here)"
    runs 'for f in rts_threshold fragmentation_threshold long_retry_limit \
            short_retry_limit aqm aql_enable aql_threshold; do \
            printf "%-26s %s\n" "$f" \
              "$(cat /sys/kernel/debug/ieee80211/'"$PHY"'/$f 2>/dev/null)"; done'
    echo
    echo "### netdev:wlan0 - the per-interface subdir"
    run sh -c "ls $dbg/netdev:wlan0/ 2>/dev/null"
    echo
    echo "### per-station dirs appear once a station associates (AP side)"
    runs "ls -d $dbg/netdev:wlan0/stations/*/ 2>/dev/null || \
          echo '(no station on this netdev)'"
    echo
    echo "### the station on wlan0 (counters; keys dir lists SLOTS, not keys)"
    runs "for s in $dbg/netdev:wlan0/stations/*; do [ -d \"\$s\" ] || continue; \
            echo \"station \${s##*/}:\"; ls \$s | tr '\\n' ' '; echo; \
            echo '  --- keys (presence only, NO key material):'; \
            ls \$s/keys 2>/dev/null | sed 's/^/    /'; done"
    echo
    echo "### mac80211_hwsim driver debugfs"
    runs 'ls /sys/kernel/debug/mac80211_hwsim/ 2>/dev/null || \
          echo "(no mac80211_hwsim debugfs node)"'
    echo
    echo "### dynamic_debug/control - toggle pr_debug() in cfg80211/mac80211"
    echo "### (cross-ref Ch.20 for using these to debug; here we only show them)"
    runs 'grep -cE "cfg80211|mac80211" /sys/kernel/debug/dynamic_debug/control \
          2>/dev/null | sed "s/^/matching pr_debug sites: /"'
    runs 'grep -E "mac80211" /sys/kernel/debug/dynamic_debug/control 2>/dev/null \
          | head -3'
} > results/config-debugfs.txt 2>&1

# 4. the nl80211 surface that replaced old /proc knobs ----------------------
{
    echo "### power save - was a /proc/sys knob on old drivers; now nl80211"
    run iw dev wlan1 get power_save
    run iw dev wlan1 set power_save off
    run iw dev wlan1 get power_save
    echo
    echo "### tx power - read over nl80211 via 'iw dev info'"
    echo "### (hwsim reports a fixed value; real per-channel limits need HW)"
    run sh -c "iw dev wlan0 info | grep -i txpower"
    echo
    echo "### RTS / fragmentation / retry thresholds - set over nl80211"
    run iw phy "$PHY" set rts 2347
    run iw phy "$PHY" set frag 2346
    run sh -c "cat /sys/kernel/debug/ieee80211/$PHY/rts_threshold"
    run sh -c "cat /sys/kernel/debug/ieee80211/$PHY/fragmentation_threshold"
    echo
    echo "### channel / interface config is nl80211 too (iw dev ... set ...)"
    run iw dev wlan0 info
} > results/config-nl80211.txt 2>&1

# 5a. apply and verify each sysctl profile ----------------------------------
{
    # bridge-nf and conntrack knobs need their modules present
    modprobe br_netfilter 2>/dev/null || true
    modprobe nf_conntrack 2>/dev/null || true
    for prof in client home-ap gateway-ap hardened; do
        f=$CFG/sysctl.d/90-wifi-$prof.conf
        echo "################################################################"
        echo "### profile: $prof  ($f)"
        echo "################################################################"
        run sysctl -p "$f"
        echo "--- verify a representative subset with sysctl -a | grep ---"
        runs 'sysctl -a 2>/dev/null | grep -E \
            "ip_forward|rp_filter|accept_redirects|send_redirects|\
accept_source_route|arp_ignore|arp_announce|icmp_echo_ignore_broadcasts|\
tcp_syncookies|bpf_jit_harden|disable_ipv6|bridge-nf-call" | sort | head -40'
        echo
    done
} > results/config-sysctl.txt 2>&1

# 5b. rfkill / regulatory / MAC randomization taking effect -----------------
{
    echo "### rfkill: block then unblock the radio (soft block)"
    run rfkill list
    run rfkill block wlan
    run rfkill list wifi
    run rfkill unblock wlan
    run rfkill list wifi
    echo
    echo "### regulatory domain: request FR and re-read. The lab kernel enforces"
    echo "### CONFIG_CFG80211_REQUIRE_SIGNED_REGDB (it loads a compiled-in X.509"
    echo "### cert, below). Normally 'iw reg set FR' applies (country FR DFS-ETSI);"
    echo "### on some VM boots the regulatory.db firmware load races and is"
    echo "### rejected, and the domain stays world (00) - a VM artifact, not a"
    echo "### real-host behaviour. (actual TX-power enforcement: not on hwsim.)"
    runs 'iw reg get | grep -m1 country'
    run iw reg set FR
    sleep 1
    runs 'iw reg get | grep -m1 country'
    runs 'dmesg | grep -iE "regulatory.db|regulatory database" | tail -2'
    echo
    echo "### MAC randomization: change wlan2's address and verify"
    run sh -c "cat /sys/class/net/wlan2/address"
    run ip link set wlan2 down
    run ip link set wlan2 address 02:00:de:ad:be:ef
    run sh -c "cat /sys/class/net/wlan2/address"
    run ip link set wlan2 up
    echo "### wpa_supplicant mac_addr / NM wifi.cloned-mac-address /"
    echo "### iwd AddressRandomization drive this per-connection (Ch.13)"
} > results/config-harden.txt 2>&1

# 6. the two audit scripts --------------------------------------------------
{
    echo "################ wifi-sysfs-audit.sh ################"
    sh "$CFG/wifi-sysfs-audit.sh" "$PHY" wlan0 2>&1 | head -120
    echo
    echo "################ wifi-harden-audit.sh (client) ################"
    sysctl -p "$CFG/sysctl.d/90-wifi-client.conf" >/dev/null 2>&1
    iw reg set FR 2>/dev/null; sleep 1
    sh "$CFG/wifi-harden-audit.sh" client 2>&1 || true
} > results/config-audit.txt 2>&1

wifi_stop 2>/dev/null || true
echo "config: wrote results/config-*.txt"
ls -1 results/config-*.txt
