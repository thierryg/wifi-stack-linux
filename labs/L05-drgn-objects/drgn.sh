#!/bin/sh
# drgn.sh SCRIPT - run a drgn script on the live kernel with the DWARF of the
# lab kernel and of the wireless modules.
# SPDX-License-Identifier: BSD-3-Clause
mods=/usr/lib/modules/$(uname -r)/kernel
set -- -s /opt/kernel/vmlinux "$@"
for ko in "$mods"/net/wireless/*.ko "$mods"/net/mac80211/*.ko "$mods"/drivers/net/wireless/virtual/*.ko; do
    m=$(basename "$ko" .ko)
    [ -d "/sys/module/$m" ] && set -- -s "$ko" "$@"
done
exec drgn --no-default-symbols "$@"
