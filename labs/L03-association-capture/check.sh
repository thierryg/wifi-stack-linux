#!/bin/sh
# Compare $OUT/labels.tsv (frame, role, sender) with expected.tsv.
# SPDX-License-Identifier: BSD-3-Clause
PATH=/opt/venv/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin
. labs/common/check-lib.sh
# right COLUMN ROLE-REGEX: in all frames whose true role matches, the column
# (2 role, 3 sender) is right
right() {
    awk -F'\t' -v col="$1" -v re="^($2)\$" '
        /^#/ { next }
        NR == FNR { if ($2 ~ re) { want[$1] = $col; n++ } next }
        ($1 in want) && $col == want[$1] { good++; delete want[$1] }
        END { exit !(n > 0 && good == n) }' "$LAB/expected.tsv" "$OUT/labels.tsv"
}
criterion "every frame has one line" \
    sh -c '[ "$(cut -f1 "$0" | sort -n | uniq | wc -l)" -eq 55 ] && [ "$(wc -l < "$0")" -eq 55 ]' "$OUT/labels.tsv"
criterion "discovery frames" right 2 'beacon|probe-.*'
criterion "the SAE exchange: commit and confirm" right 2 'sae-.*'
criterion "association request and response" right 2 'assoc-.*'
criterion "the four EAPOL messages, in order" right 2 'eapol-.'
criterion "data, action, ack, and deauth frames" right 2 'data|action|ack|deauth'
criterion "sender of the management and data frames" right 3 '[^a].*|assoc.*|action'
criterion "sender of the ACK frames" right 3 ack
verdict
