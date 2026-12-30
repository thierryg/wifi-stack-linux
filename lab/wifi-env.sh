#!/bin/sh
# wifi-env.sh - set up a Wi-Fi environment inside the lab VM.
#
#   [WIFI_RADIOS=N] . lab/wifi-env.sh
#
# (sourced by a script, as root, in the VM booted by lab/vm.sh)
#
# 1. mounts debugfs and tmpfs on the directories wpa_supplicant, hostapd, iwd,
#    NetworkManager and D-Bus write to (the guest root file system is the
#    container's, read-only);
# 2. loads mac80211_hwsim with WIFI_RADIOS (default 3) virtual radios: phy0..
#    phyN-1, each with a wlanN managed interface, all sharing one software
#    medium, so an AP on one radio and a station on another associate exactly
#    as two real devices would;
# 3. starts a system D-Bus (for iwd and NetworkManager).
#
# It exports PHYS/IFACES and defines helpers: run / runs (print a "$" line then
# the real output), wifi_ap, wifi_sta, wifi_sta_iwd, wifi_scan, wifi_monitor,
# wifi_stop. Internal helpers are named _wifi_*.
#
# WHAT WORKS on mac80211_hwsim (honestly): scanning, authentication and
# association, the WPA2 and WPA3-SAE 4-way handshake, OWE, PMF/802.11w, hostapd
# as a full AP, monitor mode and frame injection over the shared medium, and
# 802.11s mesh. WHAT IS SYNTHETIC: there is no real PHY, so bitrates/MCS,
# RSSI (hwsim reports a fixed signal) and most radiotap fields are emulated,
# DFS/radar is simulated, and real-RF-only behaviour (interference, retries,
# hidden nodes) does not occur.
#
# Never run this on a host: it is for the throw-away lab VM only.
# SPDX-License-Identifier: BSD-3-Clause

WIFI_RADIOS=${WIFI_RADIOS:-3}
WIFI_PSK=${WIFI_PSK:-labpass123}
export LC_ALL=C.UTF-8 TERM=dumb NO_COLOR=1

if [ ! -e /proc/sys/kernel/osrelease ] ||
        [ "$(cat /proc/1/comm 2>/dev/null)" = systemd ]; then
    echo "wifi-env.sh: run me inside the lab VM (lab/vm.sh), not on a host" >&2
    exit 1
fi

# run CMD...: print the command line as a reader would type it, then its output
# (stdout and stderr, colour stripped), then "[exit status N]" if it failed.
# Each command is killed after RUN_TIMEOUT seconds (default 60; status 124) so a
# tool waiting for input cannot hang a script.
RUN_TIMEOUT=${RUN_TIMEOUT:-60}
_wifi_nocolor() { sed -e 's/\x1b\[[0-9;]*[A-Za-z]//g' -e 's/[[:space:]]*$//'; }
run() {
    printf '$ %s\n' "$*"
    { timeout -k 2 "$RUN_TIMEOUT" "$@" 2>&1 </dev/null; echo "rc=$?" > /tmp/.rc; } |
        _wifi_nocolor
    _rc=$(cut -d= -f2 /tmp/.rc)
    [ "$_rc" -eq 0 ] || printf '[exit status %d]\n' "$_rc"
    return 0
}
# runs STRING: same, for a shell pipeline
runs() {
    printf '$ %s\n' "$1"
    { timeout -k 2 "$RUN_TIMEOUT" sh -c "$1" 2>&1 </dev/null; echo "rc=$?" > /tmp/.rc; } |
        _wifi_nocolor
    _rc=$(cut -d= -f2 /tmp/.rc)
    [ "$_rc" -eq 0 ] || printf '[exit status %d]\n' "$_rc"
    return 0
}

# _wifi_wait "description" max_tenths command...: poll until command succeeds
_wifi_wait() {
    _desc=$1 _max=$2; shift 2
    _i=0
    until "$@" >/dev/null 2>&1; do
        _i=$((_i + 1))
        [ "$_i" -gt "$_max" ] && { echo "wifi-env.sh: timeout waiting for $_desc" >&2; return 1; }
        sleep 0.1
    done
    return 0
}

# --- writable overlays + debugfs ---------------------------------------------
mountpoint -q /sys/kernel/debug || mount -t debugfs none /sys/kernel/debug
for d in /run /var/lib/dbus /var/lib/iwd /var/lib/NetworkManager \
         /etc/NetworkManager/system-connections /var/log /root /tmp/wifi; do
    mkdir -p "$d" 2>/dev/null
    mountpoint -q "$d" || mount -t tmpfs -o mode=0755 tmpfs "$d" 2>/dev/null
done
mkdir -p /run/dbus /tmp/wifi
dbus-uuidgen --ensure=/var/lib/dbus/machine-id 2>/dev/null
[ -S /run/dbus/system_bus_socket ] || dbus-daemon --system --fork --nopidfile 2>/dev/null

# --- virtual radios ----------------------------------------------------------
modprobe mac80211_hwsim radios="$WIFI_RADIOS" 2>/dev/null
_wifi_wait "hwsim radios" 150 sh -c '[ -d /sys/class/ieee80211/phy0 ]'

PHYS=$(for p in /sys/class/ieee80211/phy*; do echo "${p##*/}"; done | sort -V | tr '\n' ' ')
IFACES=$(for i in /sys/class/ieee80211/*/device/net/*; do echo "${i##*/}"; done \
         | sort -V | tr '\n' ' ')
export PHYS IFACES
for _i in $IFACES; do ip link set "$_i" up 2>/dev/null; done

_WIFI_HOSTAPD_PIDS="" _WIFI_WPAS_PIDS="" _WIFI_IWD_PID="" _WIFI_NM_PID=""

# _wifi_hostapd_conf FILE MODE SSID CHAN IFACE: write a hostapd.conf
_wifi_hostapd_conf() {
    _f=$1 _mode=$2 _ssid=$3 _chan=$4 _if=$5
    # 2.4 GHz (hw_mode=g) for channels 1-14, 5 GHz (hw_mode=a) above
    if [ "$_chan" -ge 32 ]; then _hw=a; else _hw=g; fi
    {
        echo "interface=$_if"
        echo "driver=nl80211"
        echo "ctrl_interface=/var/run/hostapd"
        echo "ctrl_interface_group=0"
        echo "ssid=$_ssid"
        echo "hw_mode=$_hw"
        echo "channel=$_chan"
        echo "ieee80211n=1"
        case $_mode in
            open) : ;;
            wpa2)
                echo "wpa=2"; echo "wpa_key_mgmt=WPA-PSK"
                echo "rsn_pairwise=CCMP"; echo "wpa_passphrase=$WIFI_PSK" ;;
            wpa3|sae)
                echo "wpa=2"; echo "wpa_key_mgmt=SAE"; echo "ieee80211w=2"
                echo "rsn_pairwise=CCMP"; echo "sae_pwe=2"
                echo "sae_password=$WIFI_PSK" ;;
            owe)
                echo "wpa=2"; echo "wpa_key_mgmt=OWE"; echo "ieee80211w=2"
                echo "rsn_pairwise=CCMP" ;;
        esac
    } > "$_f"
}

# wifi_ap [MODE] [IFACE] [SSID] [CHAN]: start a hostapd AP, wait until enabled.
# MODE = open|wpa2|wpa3|owe (default wpa2).
wifi_ap() {
    _mode=${1:-wpa2}; _if=${2:-wlan0}; _ssid=${3:-lab-$_mode}; _chan=${4:-6}
    _conf=/tmp/wifi/hostapd-$_if.conf
    _wifi_hostapd_conf "$_conf" "$_mode" "$_ssid" "$_chan" "$_if"
    hostapd -B -P "/tmp/wifi/hostapd-$_if.pid" "$_conf" \
        > "/tmp/wifi/hostapd-$_if.log" 2>&1
    if _wifi_wait "hostapd on $_if" 100 \
            sh -c "hostapd_cli -i $_if status 2>/dev/null | grep -q 'state=ENABLED'"; then
        echo "[wifi_ap: $_mode AP '$_ssid' on $_if, channel $_chan]"
    else
        echo "[wifi_ap: FAILED, see /tmp/wifi/hostapd-$_if.log]"; tail -5 "/tmp/wifi/hostapd-$_if.log"
    fi
    _WIFI_HOSTAPD_PIDS="$_WIFI_HOSTAPD_PIDS $_if"
}

# _wifi_wpas_conf FILE MODE SSID: write a wpa_supplicant.conf network block
_wifi_wpas_conf() {
    _f=$1 _mode=$2 _ssid=$3
    {
        echo "ctrl_interface=/run/wpa_supplicant"
        echo "update_config=1"
        echo "network={"
        echo "        ssid=\"$_ssid\""
        case $_mode in
            open) echo "        key_mgmt=NONE" ;;
            wpa2) echo "        key_mgmt=WPA-PSK"; echo "        psk=\"$WIFI_PSK\"" ;;
            wpa3|sae)
                echo "        key_mgmt=SAE"; echo "        ieee80211w=2"
                echo "        psk=\"$WIFI_PSK\"" ;;
            owe) echo "        key_mgmt=OWE"; echo "        ieee80211w=2" ;;
        esac
        echo "}"
    } > "$_f"
}

# wifi_sta [MODE] [IFACE] [SSID]: associate a wpa_supplicant station, wait for
# wpa_state=COMPLETED. MODE = open|wpa2|wpa3|owe (default wpa2).
wifi_sta() {
    _mode=${1:-wpa2}; _if=${2:-wlan1}; _ssid=${3:-lab-$_mode}
    _conf=/tmp/wifi/wpas-$_if.conf
    _wifi_wpas_conf "$_conf" "$_mode" "$_ssid"
    wpa_supplicant -B -i "$_if" -c "$_conf" -P "/tmp/wifi/wpas-$_if.pid" \
        > "/tmp/wifi/wpas-$_if.log" 2>&1
    if _wifi_wait "association on $_if" 150 \
            sh -c "wpa_cli -i $_if status 2>/dev/null | grep -q 'wpa_state=COMPLETED'"; then
        echo "[wifi_sta: $_if associated to '$_ssid' ($_mode)]"
    else
        echo "[wifi_sta: FAILED, see /tmp/wifi/wpas-$_if.log]"; tail -8 "/tmp/wifi/wpas-$_if.log"
    fi
    _WIFI_WPAS_PIDS="$_WIFI_WPAS_PIDS $_if"
}

# wifi_sta_iwd [IFACE]: start iwd (it manages all remaining phys). The caller
# then drives it with iwctl.
wifi_sta_iwd() {
    [ -n "$_WIFI_IWD_PID" ] && return 0
    /usr/libexec/iwd -d >/tmp/wifi/iwd.log 2>&1 &
    _WIFI_IWD_PID=$!
    _wifi_wait "iwd D-Bus name" 100 \
        sh -c "busctl --system status net.connman.iwd >/dev/null 2>&1"
    echo "[wifi_sta_iwd: iwd started (pid $_WIFI_IWD_PID)]"
}

# wifi_nm: start NetworkManager (uses wpa_supplicant as its backend here).
wifi_nm() {
    [ -n "$_WIFI_NM_PID" ] && return 0
    wpa_supplicant -u -B -P /tmp/wifi/wpas-nm.pid >/tmp/wifi/wpas-nm.log 2>&1
    /usr/sbin/NetworkManager --no-daemon >/tmp/wifi/nm.log 2>&1 &
    _WIFI_NM_PID=$!
    _wifi_wait "NetworkManager D-Bus name" 150 \
        sh -c "busctl --system status org.freedesktop.NetworkManager >/dev/null 2>&1"
    echo "[wifi_nm: NetworkManager started (pid $_WIFI_NM_PID)]"
}

# wifi_ap_netns [MODE] [SSID] [CHAN]: start a hostapd AP (default WPA2) on wlan0
# moved into a dedicated network namespace 'apns', give it 10.42.0.1/24, and run
# dnsmasq there as a DHCP server. A station daemon in the root namespace (iwd,
# NetworkManager) then sees only wlan1, but still associates over the shared
# hwsim medium and gets a real DHCP lease so the connection completes.
_WIFI_APNS=""
wifi_ap_netns() {
    _mode=${1:-wpa2}; _ssid=${2:-lab-$_mode}; _chan=${3:-6}
    ip netns add apns 2>/dev/null
    iw phy phy0 set netns name apns 2>/dev/null
    _conf=/tmp/wifi/hostapd-apns.conf
    _wifi_hostapd_conf "$_conf" "$_mode" "$_ssid" "$_chan" wlan0
    ip netns exec apns ip link set lo up 2>/dev/null
    ip netns exec apns ip link set wlan0 up 2>/dev/null
    ip netns exec apns hostapd -B "$_conf" >/tmp/wifi/hostapd-apns.log 2>&1
    _wifi_wait "netns AP on wlan0" 100 \
        sh -c "ip netns exec apns hostapd_cli -i wlan0 status 2>/dev/null | grep -q state=ENABLED"
    ip netns exec apns ip addr add 10.42.0.1/24 dev wlan0 2>/dev/null
    ip netns exec apns dnsmasq --interface=wlan0 --bind-interfaces --port=0 \
        --dhcp-range=10.42.0.10,10.42.0.100,255.255.255.0,2h \
        --dhcp-leasefile=/tmp/wifi/dnsmasq.leases --pid-file=/tmp/wifi/dnsmasq.pid \
        --no-resolv --no-hosts 2>/dev/null
    _WIFI_APNS=apns
    echo "[wifi_ap_netns: $_mode AP '$_ssid' ch $_chan in netns apns; DHCP 10.42.0.1/24]"
}
_wifi_apns_stop() {
    [ -n "$_WIFI_APNS" ] || return 0
    [ -f /tmp/wifi/dnsmasq.pid ] && kill "$(cat /tmp/wifi/dnsmasq.pid)" 2>/dev/null
    ip netns exec apns pkill -x hostapd 2>/dev/null
    ip netns del apns 2>/dev/null
}

# wifi_scan [IFACE]: trigger a scan and print the BSS table (iw).
wifi_scan() {
    _if=${1:-wlan1}
    iw dev "$_if" scan 2>/dev/null
}

# wifi_monitor [PHY] [NAME]: add a monitor interface on PHY and bring it up.
wifi_monitor() {
    _phy=${1:-phy0}; _name=${2:-mon0}
    iw phy "$_phy" interface add "$_name" type monitor 2>/dev/null
    ip link set "$_name" up 2>/dev/null
    echo "[wifi_monitor: $_name on $_phy]"
}

wifi_stop() {
    for _if in $_WIFI_WPAS_PIDS; do wpa_cli -i "$_if" terminate >/dev/null 2>&1; done
    for _if in $_WIFI_HOSTAPD_PIDS; do
        [ -f "/tmp/wifi/hostapd-$_if.pid" ] && kill "$(cat "/tmp/wifi/hostapd-$_if.pid")" 2>/dev/null
    done
    [ -n "$_WIFI_NM_PID" ] && kill "$_WIFI_NM_PID" 2>/dev/null
    [ -n "$_WIFI_IWD_PID" ] && kill "$_WIFI_IWD_PID" 2>/dev/null
    pkill -x wpa_supplicant 2>/dev/null
    _wifi_apns_stop
    return 0
}
