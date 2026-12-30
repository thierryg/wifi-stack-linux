SUMMARY = "Wi-Fi of the ACME board: firmware, NVRAM, regulatory database, daemon"
inherit packagegroup
RDEPENDS:${PN} = "\
    acme-wifi-nvram \
    kernel-module-brcmfmac \
    linux-firmware-bcm43455 \
    wireless-regdb-static \
    wpa-supplicant \
    iw \
"
