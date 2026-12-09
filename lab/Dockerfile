# Lab image for "Wi-Fi and IEEE 802.11 on GNU/Linux".
#
# Debian 13 (trixie) with:
#  - Linux $KERNEL_VERSION, built with cfg80211 / mac80211 / mac80211_hwsim and
#    everything a WPA2/WPA3 station and AP need (lab/wifi.fragment), booted
#    under QEMU/KVM by virtme-ng (lab/vm.sh): the guest uses the container's own
#    root file system, read-only;
#  - the Wi-Fi user space of Chapter 15: iw, wpa_supplicant 2.11 (wpa_cli,
#    wpa_passphrase), hostapd 2.11 (hostapd_cli), iwd 3.x (iwctl),
#    NetworkManager (nmcli), rfkill, iproute2, bridge-utils, dnsmasq,
#    wireless-regdb, ethtool, and the deprecated wireless-tools (iwconfig/iwlist)
#    kept for the 2.x -> 2026 translation;
#  - capture/analysis: tcpdump, tshark + wireshark-common, tcpreplay, scapy;
#  - the offensive/WIDS catalogue of Chapters 18-19, for their --help and for
#    the frames that mac80211_hwsim's shared medium actually carries:
#    aircrack-ng, hcxdumptool, hcxtools, mdk4, reaver, bully, bettercap,
#    nmap, macchanger.
#
# Every radio in the lab is virtual (mac80211_hwsim, created inside the VM by
# lab/wifi-env.sh): nothing touches the host's Wi-Fi, its wpa_supplicant or its
# NetworkManager, and no frame ever reaches real RF.
# SPDX-License-Identifier: BSD-3-Clause
FROM debian:trixie

# tshark asks whether non-root users may capture: answer no, non-interactively
RUN echo 'wireshark-common wireshark-common/install-setuid boolean false' \
        | debconf-set-selections \
    && apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        gcc make bc bison flex libelf-dev libssl-dev cpio kmod xz-utils zstd \
        curl ca-certificates gnupg file patch pkg-config \
        libnl-3-dev libnl-genl-3-dev libdbus-1-dev libpcap-dev \
        qemu-system-x86 busybox-static udev python3 python3-venv \
        dbus dbus-daemon dbus-bin libglib2.0-bin python3-dbus python3-gi \
        systemd rfkill util-linux iproute2 bridge-utils iputils-ping procps \
        psmisc pciutils usbutils strace expect shellcheck less \
        iw wireless-regdb wpasupplicant hostapd iwd network-manager \
        dnsmasq isc-dhcp-client dhcpcd-base ethtool wireless-tools \
        python3-scapy python3-pyroute2 tshark tcpdump wireshark-common tcpreplay \
        aircrack-ng hcxdumptool hcxtools mdk4 reaver bully bettercap nmap macchanger \
    && rm -rf /var/lib/apt/lists/*

RUN python3 -m venv /opt/venv && /opt/venv/bin/pip install --no-cache-dir virtme-ng
ENV PATH=/opt/venv/bin:$PATH

# --- Kernel -------------------------------------------------------------------
# Downloaded from kernel.org and checked against its sha256sums.asc. Only the
# bzImage, .config and System.map are kept (in $KIMG_DIR) and the modules are
# installed in /lib/modules: the source tree is removed in the same layer.
ARG KERNEL_VERSION=7.3.8
ENV KERNEL_VERSION=$KERNEL_VERSION KIMG_DIR=/opt/kernel
COPY wifi.fragment config-check.sh /opt/
RUN set -e; major=${KERNEL_VERSION%%.*}; cd /opt; \
    curl -fsSLO https://cdn.kernel.org/pub/linux/kernel/v$major.x/linux-$KERNEL_VERSION.tar.xz; \
    curl -fsSL https://cdn.kernel.org/pub/linux/kernel/v$major.x/sha256sums.asc \
      | grep " linux-$KERNEL_VERSION.tar.xz\$" | sha256sum -c -; \
    tar xf linux-$KERNEL_VERSION.tar.xz; rm linux-$KERNEL_VERSION.tar.xz; \
    cd linux-$KERNEL_VERSION; \
    vng --kconfig >/dev/null; \
    ./scripts/kconfig/merge_config.sh -m .config kernel/configs/kvm_guest.config \
        /opt/wifi.fragment >/dev/null; \
    make -s olddefconfig; sh /opt/config-check.sh /opt/wifi.fragment .config; \
    make -s -j"$(nproc)" bzImage modules >/tmp/build.log 2>&1 \
        || { tail -40 /tmp/build.log; exit 1; }; \
    make -s modules_install INSTALL_MOD_STRIP=1 >/dev/null; \
    mkdir -p $KIMG_DIR; cp arch/x86/boot/bzImage .config System.map $KIMG_DIR/; \
    make -s kernelrelease > $KIMG_DIR/release; \
    cd /opt; rm -rf linux-$KERNEL_VERSION /tmp/build.log

# Regulatory database: the vanilla kernel compiles in the upstream wireless-regdb
# signing certificate, so it accepts regulatory.db-upstream but NOT Debian's
# separately-signed copy (REQUIRE_SIGNED_REGDB is a non-promptable 'default y').
# Point the alternatives at the upstream db so "iw reg set <CC>" actually
# applies in the lab.
RUN ln -sf regulatory.db-upstream /lib/firmware/regulatory.db \
 && ln -sf regulatory.db.p7s-upstream /lib/firmware/regulatory.db.p7s

# iwd configuration for the lab (enables the network-configuration code paths
# so "iwctl station ... connect" brings the link fully up without an external
# DHCP client).
COPY iwd-main.conf /etc/iwd/main.conf
WORKDIR /work
