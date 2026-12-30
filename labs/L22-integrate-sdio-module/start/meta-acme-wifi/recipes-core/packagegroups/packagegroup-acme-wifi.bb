SUMMARY = "Wi-Fi of the ACME board: firmware, NVRAM, regulatory database, daemon"
inherit packagegroup
# TODO: firmware, regulatory database
RDEPENDS:${PN} = "\
    acme-wifi-nvram \
    wpa-supplicant \
"
