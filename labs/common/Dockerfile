# Course lab image: Linux 7.3 debug kernel + hostap 2.12 + tracing tools.
#
#   make course-image            (build context: the repository's lab/ and labs/common/)
#
# Stages are independent so BuildKit builds them in parallel:
#   kernel    7.3.x with BTF, lockdep, KASAN, KUnit; keeps a module build tree
#   compat-*  prepared trees of the oldest and newest kernels, to compile-test
#             the toy drivers of Module 17
#   hostap    hostapd and wpa_supplicant 2.12 (Debian ships an older release)
#   wmediumd  the simulated-medium daemon
# Everything runs in a VM on mac80211_hwsim: no frame reaches real RF.
# SPDX-License-Identifier: BSD-3-Clause
FROM debian:trixie AS toolchain
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        gcc make bc bison flex libelf-dev libssl-dev libdw-dev cpio kmod xz-utils zstd rsync \
        curl ca-certificates file patch pkg-config git dwarves python3 python3-venv \
        libnl-3-dev libnl-genl-3-dev libnl-route-3-dev libdbus-1-dev libconfig-dev libevent-dev \
    && rm -rf /var/lib/apt/lists/*
ARG JOBS=12
ENV JOBS=$JOBS
# fetch-kernel VERSION DIR: download from kernel.org, check the sum, unpack
RUN printf '%s\n' '#!/bin/sh' 'set -eu' 'v=$1; d=$2; m=${v%%.*}; cd /tmp' \
      'base=https://cdn.kernel.org/pub/linux/kernel/v$m.x' \
      'curl -fsSLO --retry 3 $base/linux-$v.tar.xz' \
      'curl -fsSL --retry 3 $base/sha256sums.asc | grep " linux-$v.tar.xz\$" | sha256sum -c -' \
      'mkdir -p "$d"; tar xf linux-$v.tar.xz -C "$d" --strip-components=1; rm linux-$v.tar.xz' \
      > /usr/local/bin/fetch-kernel && chmod +x /usr/local/bin/fetch-kernel

FROM toolchain AS kernel
ARG KERNEL_VERSION=7.3.11
RUN python3 -m venv /opt/venv && /opt/venv/bin/pip install --no-cache-dir virtme-ng
RUN fetch-kernel "$KERNEL_VERSION" /src
COPY lab/wifi.fragment lab/config-check.sh labs/common/course.fragment /opt/
RUN set -e; cd /src; PATH=/opt/venv/bin:$PATH; \
    grep -v DEBUG_INFO_NONE /opt/wifi.fragment > /opt/base.fragment; \
    vng --kconfig >/dev/null; \
    ./scripts/kconfig/merge_config.sh -m .config kernel/configs/kvm_guest.config \
        /opt/base.fragment /opt/course.fragment >/dev/null; \
    make -s olddefconfig; \
    sh /opt/config-check.sh /opt/base.fragment .config; \
    sh /opt/config-check.sh /opt/course.fragment .config; \
    make -s -j"$JOBS" bzImage modules >/tmp/build.log 2>&1 || { tail -40 /tmp/build.log; exit 1; }; \
    mkdir -p /out/opt/kernel; make -s modules_install INSTALL_MOD_PATH=/out/usr >/dev/null; \
    cp arch/x86/boot/bzImage .config System.map vmlinux /out/opt/kernel/; \
    make -s kernelrelease > /out/opt/kernel/release; rel=$(cat /out/opt/kernel/release); \
    make -s run-command KBUILD_RUN_COMMAND='$(srctree)/scripts/package/install-extmod-build /out/opt/kernel/build'; \
    ln -sfn /opt/kernel/build "/out/usr/lib/modules/$rel/build"

# Trees for compile tests only: configured and prepared, never built. Symbol
# versions are absent, so modpost runs with KBUILD_MODPOST_WARN=1.
FROM toolchain AS compat-old
ARG KERNEL_OLDEST=6.1.196
RUN set -e; fetch-kernel "$KERNEL_OLDEST" /src; cd /src; make -s x86_64_defconfig; \
    ./scripts/config -m CFG80211 -m MAC80211; make -s olddefconfig; make -s -j4 modules_prepare; \
    rm -rf Documentation drivers sound fs samples tools/testing arch/[!x]* arch/xtensa .git

FROM toolchain AS compat-new
ARG KERNEL_NEWEST=7.4
RUN set -e; fetch-kernel "$KERNEL_NEWEST" /src; cd /src; make -s x86_64_defconfig; \
    ./scripts/config -m CFG80211 -m MAC80211; make -s olddefconfig; make -s -j4 modules_prepare; \
    rm -rf Documentation drivers sound fs samples tools/testing arch/[!x]* arch/xtensa .git

FROM toolchain AS hostap
ARG HOSTAP_VERSION=2.12.2
ARG HOSTAPD_SHA256=f5288647328d761c618929a5b3f012ab534bbaaff597975f4f53332126e31f44
ARG WPAS_SHA256=69355cba5418b1beefbb0ab1dee8516ad863b19abab942b22535b6cd113012c5
COPY labs/common/hostap.config /opt/
RUN set -e; mkdir -p /out/usr/local/sbin /src; cd /src; \
    for p in hostapd:$HOSTAPD_SHA256 wpa_supplicant:$WPAS_SHA256; do \
      n=${p%%:*}; f=$n-$HOSTAP_VERSION.tar.gz; \
      curl -fsSLO --retry 3 https://w1.fi/releases/$f; \
      echo "${p#*:}  $f" | sha256sum -c -; tar xf $f; \
      d=$n-$HOSTAP_VERSION/$n; cp $d/defconfig $d/.config; cat /opt/hostap.config >> $d/.config; \
      make -s -C $d -j4 BINDIR=/usr/local/sbin; \
    done; \
    cp hostapd-*/hostapd/hostapd hostapd-*/hostapd/hostapd_cli \
       wpa_supplicant-*/wpa_supplicant/wpa_supplicant wpa_supplicant-*/wpa_supplicant/wpa_cli \
       wpa_supplicant-*/wpa_supplicant/wpa_passphrase /out/usr/local/sbin/

FROM toolchain AS wmediumd
ARG WMEDIUMD_COMMIT=717e5d7fcc23eecbc8e32bd897a8fd4b1e3ba640
RUN set -e; git init -q /src; cd /src; git remote add origin https://github.com/bcopeland/wmediumd; \
    git fetch -q --depth 1 origin "$WMEDIUMD_COMMIT"; git checkout -q FETCH_HEAD; \
    make -s; mkdir -p /out/usr/local/bin; cp wmediumd/wmediumd /out/usr/local/bin/

FROM debian:trixie AS lab
RUN echo 'wireshark-common wireshark-common/install-setuid boolean false' | debconf-set-selections \
    && apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        gcc make bc libelf-dev libssl-dev kmod xz-utils zstd pkg-config sparse file \
        libnl-3-dev libnl-genl-3-dev libnl-route-3-dev libconfig11 libevent-2.1-7t64 \
        qemu-system-x86 busybox-static udev python3 python3-venv \
        dbus dbus-daemon dbus-bin python3-dbus python3-gi python3-pytest \
        systemd rfkill util-linux iproute2 bridge-utils iputils-ping procps psmisc strace less \
        iw wireless-regdb iwd dnsmasq ethtool iperf3 jq openssl ca-certificates \
        trace-cmd bpftrace python3-scapy python3-pyroute2 tshark tcpdump shellcheck \
        device-tree-compiler \
    && rm -rf /var/lib/apt/lists/*
RUN python3 -m venv --system-site-packages /opt/venv \
    && /opt/venv/bin/pip install --no-cache-dir virtme-ng drgn
ENV PATH=/opt/venv/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
    KIMG_DIR=/opt/kernel
COPY --from=kernel /out/ /
COPY --from=compat-old /src /opt/compat/oldest
COPY --from=compat-new /src /opt/compat/newest
COPY --from=hostap /out/ /
COPY --from=wmediumd /out/ /
# The vanilla kernel trusts the upstream regdb certificate, not Debian's
RUN ln -sf regulatory.db-upstream /lib/firmware/regulatory.db \
 && ln -sf regulatory.db.p7s-upstream /lib/firmware/regulatory.db.p7s
WORKDIR /work
