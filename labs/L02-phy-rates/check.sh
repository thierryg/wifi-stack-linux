#!/bin/sh
# Compare $OUT/rates.tsv with the published tables, and $OUT/airtime.tsv with
# durations worked out by hand in trainer.md.
# SPDX-License-Identifier: BSD-3-Clause
PATH=/opt/venv/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin
. labs/common/check-lib.sh

# generation GEN: every published case of GEN is present and matches, within
# one unit of the last digit the source publishes
generation() {
    awk -v gen="$1" '
        /^#/ { next }
        $1 != gen { next }
        { key = $1 " " $2 " " $3 " " $4 " " $5 }
        NR == FNR { want[key] = $6; n++; next }
        key in want {
            w = want[key]; ok = ($6 == w)
            if (w != "invalid" && $6 ~ /^[0-9.]+$/) {
                unit = (w ~ /\./) ? 0.1 : 1
                d = $6 - w; if (d < 0) d = -d
                ok = (d <= unit)
            }
            good += ok; delete want[key]
        }
        END { exit !(n > 0 && good == n) }' "$LAB/expected.tsv" "$OUT/rates.tsv"
}
# between NAME LOW HIGH: value of an airtime line
between() {
    awk -v n="$1" -v lo="$2" -v hi="$3" '
        $1 == n && $2 + 0 >= lo && $2 + 0 <= hi { ok = 1 } END { exit !ok }' "$OUT/airtime.tsv"
}
for gen in HT VHT HE EHT; do
    criterion "$gen rates match the published table" generation "$gen"
done
criterion "1554 bytes at 54 Mbit/s last 252 us" between legacy_54m_us 252 252
criterion "an ACK at 24 Mbit/s lasts 28 us" between ack_24m_us 28 28
criterion "one frame per exchange wastes the 1201 Mbit/s link" between goodput_he80_2ss_1 55 57
criterion "64 aggregated frames use most of it" between goodput_he80_2ss_64 880 893
verdict
