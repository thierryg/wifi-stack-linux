#!/bin/sh
# check.sh - L22: device tree, image recipe, and boot log diagnosis.
# SPDX-License-Identifier: BSD-3-Clause
# shellcheck source=labs/common/check-lib.sh
. labs/common/check-lib.sh
dtb=$OUT/merged.dtb
mmc=/bus@30000000/mmc@30b40000

prop() { fdtget "$dtb" "$1" "$2"; }                    # prop NODE PROPERTY
flag() { fdtget -p "$dtb" "$mmc" | grep -qx "$1"; }    # flag PROPERTY
is() { [ "$(prop "$1" "$2" 2>/dev/null)" = "$3" ]; }
# node_of PHANDLE: path of the node that carries it (top level only)
node_of() {
    for n in $(fdtget -l "$dtb" /); do
        [ "$(fdtget "$dtb" "/$n" phandle 2>/dev/null)" = "$1" ] && { echo "/$n"; return; }
    done
    return 1
}
pwrseq() { node_of "$(prop "$mmc" mmc-pwrseq)"; }
pwrseq_ok() {
    p=$(pwrseq) && [ "$(prop "$p" compatible)" = mmc-pwrseq-simple ] &&
        [ "$(prop "$p" reset-gpios | awk '{ print $3 }')" = 1 ]    # GPIO_ACTIVE_LOW
}
clock_ok() {
    p=$(pwrseq) && [ "$(prop "$p" clock-names)" = ext_clock ] &&
        c=$(node_of "$(prop "$p" clocks)") && [ "$(prop "$c" clock-frequency)" = 32768 ]
}
wifi_ok() {
    is "$mmc/wifi@1" reg 1 &&
        prop "$mmc/wifi@1" compatible | grep -qx 'brcm,bcm43455-fmac brcm,bcm4329-fmac'
}
irq_ok() {
    is "$mmc/wifi@1" interrupt-names host-wake && prop "$mmc/wifi@1" interrupts
}
# The board name in the NVRAM file is the first compatible of the root node
nvram_ok() {
    board=$(prop / compatible | awk '{ print $1 }' | tr / -)
    grep -qxF "nvram brcmfmac43455-sdio.$board.txt" "$OUT/layer.txt"
}
layer() { for l in "$@"; do grep -qxF "$l" "$OUT/layer.txt" || return 1; done; }
kernel_ok() {
    layer "kernel CONFIG_PWRSEQ_SIMPLE=y" "kernel CONFIG_CFG80211=m" \
        "kernel CONFIG_BRCMFMAC=m" "kernel CONFIG_BRCMFMAC_SDIO=y"
}
packages_ok() {
    layer "package acme-wifi-nvram" "package linux-firmware-bcm43455" \
        "package wireless-regdb-static" "package wpa-supplicant" "package kernel-module-brcmfmac"
}
buildroot_ok() {
    layer "buildroot BR2_PACKAGE_LINUX_FIRMWARE_BRCM_BCM43XXX=y" \
        "buildroot BR2_PACKAGE_WIRELESS_REGDB=y" "buildroot BR2_PACKAGE_WPA_SUPPLICANT_NL80211=y"
}
# The stage the learner wrote must be the one the parser found in that log
diagnosed() {
    want=$(awk -F '\t' '$1 == "RESULT" { print $2 }' "$OUT/bootlog-$1.tsv")
    got=$(awk -F '\t' -v c="$1" '$1 == c { print $2 }' "$OUT/diagnosis.txt")
    [ -n "$want" ] && [ "$got" = "$want" ]
}

criterion "the fragment compiles and merges into the board" test -s "$dtb"
criterion "SDIO host enabled, 4-bit, card declared non-removable" \
    sh -c "[ \"\$(fdtget '$dtb' $mmc status)\" = okay ] && [ \"\$(fdtget '$dtb' $mmc bus-width)\" = 4 ] &&
           fdtget -p '$dtb' $mmc | grep -qx non-removable"
criterion "the card is powered in suspend, for wake on WLAN" flag keep-power-in-suspend
criterion "mmc-pwrseq points to a sequence that drives the enable pin as an active-low reset" pwrseq_ok
criterion "the power sequence supplies the 32.768 kHz clock" clock_ok
criterion "wifi@1 has the chip and the fallback compatible strings" wifi_ok
criterion "the host-wake interrupt is described" irq_ok
criterion "the image has the NVRAM file under the name this board requests" nvram_ok
criterion "kernel fragment: power sequence, and cfg80211 and brcmfmac as modules" kernel_ok
criterion "image: firmware, regulatory database, driver, and daemon" packages_ok
criterion "Buildroot fragment: firmware, regulatory database, nl80211 daemon" buildroot_ok
criterion "the healthy boot log reaches the last stage" \
    grep -q "^RESULT	none" "$OUT/bootlog-good.tsv"
for c in a b c; do
    criterion "boot log $c: first failing stage identified" diagnosed "$c"
done
verdict
