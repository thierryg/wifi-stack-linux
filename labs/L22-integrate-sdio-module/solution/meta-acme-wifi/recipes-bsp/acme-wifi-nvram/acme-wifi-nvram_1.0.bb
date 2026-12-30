SUMMARY = "Board-specific NVRAM file for the CYW43455 module of the ACME board"
DESCRIPTION = "brcmfmac requests brcm/brcmfmac43455-sdio.<board>.txt first, \
where <board> is the first compatible string of the device tree root. \
The probe fails when neither this file nor brcmfmac43455-sdio.txt exists."
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/MIT;md5=0835ade698e0bcf8506ecda2f7b4f302"

# First compatible string of the root node, with any '/' replaced by '-'
ACME_BOARD_TYPE ?= "acme,wifi-gw"

SRC_URI = "file://brcmfmac43455-sdio.acme,wifi-gw.txt"
S = "${UNPACKDIR}"

inherit allarch

do_configure[noexec] = "1"
do_compile[noexec] = "1"

do_install() {
    install -d ${D}${nonarch_base_libdir}/firmware/brcm
    install -m 0644 "${UNPACKDIR}/brcmfmac43455-sdio.${ACME_BOARD_TYPE}.txt" \
        ${D}${nonarch_base_libdir}/firmware/brcm/
}

FILES:${PN} = "${nonarch_base_libdir}/firmware/brcm"
RDEPENDS:${PN} = "linux-firmware-bcm43455"
