#!/bin/sh
# bench.sh DIR - build and test the files of DIR (start/ or solution/).
#
# Needs no radio: dtc, fdtoverlay, cpp, and python3 only, so it also runs outside
# the VM with OUT set. Results: $OUT/merged.dtb, layer.txt, bootlog-*.tsv.
# SPDX-License-Identifier: BSD-3-Clause
: "${LAB:?set by labs/common/lab-run.sh}" "${OUT:?set by labs/common/lab-run.sh}"
dir=${1:?usage: bench.sh DIR}
mkdir -p "$OUT"
# dt-bindings headers: any prepared kernel tree has them
for inc in ${DT_INCLUDE:-} /opt/compat/newest/include /opt/kernel/build/include; do
    [ -d "$inc/dt-bindings" ] && break
done

echo "== 1. Device tree"
dts() { # dts SOURCE OUTPUT
    cpp -nostdinc -undef -D__DTS__ -x assembler-with-cpp -I "$inc" "$1" "$OUT/tmp.dts" &&
        dtc -@ -I dts -O dtb -o "$2" "$OUT/tmp.dts"
}
rm -f "$OUT/merged.dtb"
dts "$LAB/board/acme-wifi-gw.dts" "$OUT/board.dtb" &&
    dts "$dir/wifi-sdio.dtso" "$OUT/wifi-sdio.dtbo" &&
    fdtoverlay -i "$OUT/board.dtb" -o "$OUT/merged.dtb" "$OUT/wifi-sdio.dtbo" &&
    dtc -I dtb -O dts "$OUT/merged.dtb" > "$OUT/merged.dts" 2>/dev/null
rm -f "$OUT/tmp.dts"

echo "== 2. Image recipe"
(cd "$dir" && find . -type f ! -name run.sh | sort) | tee "$OUT/files.txt"
# The installed names are what the driver asks for: collect them for check.sh
{
    find "$dir" -path '*acme-wifi-nvram*' -name 'brcmfmac*.txt' -exec basename {} \; | sed 's/^/nvram /'
    cat "$dir"/meta-acme-wifi/recipes-kernel/linux/files/*.cfg 2>/dev/null | grep '^CONFIG_' | sed 's/^/kernel /'
    cat "$dir"/meta-acme-wifi/recipes-core/packagegroups/*.bb 2>/dev/null |
        grep -oE '^ +[a-z0-9-]+' | sed 's/^ */package /'
    grep -h '^BR2_' "$dir/buildroot.fragment" 2>/dev/null | sed 's/^/buildroot /'
} > "$OUT/layer.txt"

echo "== 3. Boot logs"
for c in good a b c; do
    python3 "$LAB/bootlog-check.py" "$LAB/samples/boot-$c.log" > "$OUT/bootlog-$c.tsv"
    echo "boot-$c.log: $(tail -1 "$OUT/bootlog-$c.tsv")"
done
if [ -f "$dir/diagnosis.txt" ]; then cp "$dir/diagnosis.txt" "$OUT/"; fi
