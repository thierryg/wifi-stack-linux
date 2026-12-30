#!/bin/sh
# Verify the learner's records.tsv parsed the synthetic TLV container correctly.
# Tests the learner's output in $OUT, not the parser's internals.
# SPDX-License-Identifier: BSD-3-Clause
PATH=/opt/venv/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin
. labs/common/check-lib.sh

TSV="$OUT/records.tsv"
FW="$OUT/fw.bin"

count_is() { [ "$(grep -c '	' "$TSV" 2>/dev/null)" = "$1" ]; }

# a record with the given type / offset / length exists
has_rec() {
    awk -v t="$1" -v o="$2" -v n="$3" '$1==t && $2==o && $3==n {f=1}
        END{exit !f}' "$TSV"
}
# the signature (type 5) is the last line
sig_last() {
    [ "$(awk 'END{print $1}' "$TSV")" = "5" ]
}
# the records cover the file with no gap: first payload at 16, and the last
# record ends at the file size
covers_file() {
    sz=$(wc -c < "$FW")
    awk -v sz="$sz" 'NR==1{if ($2!=16) exit 1}
        {end=$2+$3} END{exit !(end==sz)}' "$TSV"
}
# the version value really decodes to the expected string
version_ok() {
    off=$(awk '$1==1{print $2; exit}' "$TSV")
    len=$(awk '$1==1{print $3; exit}' "$TSV")
    [ -n "$off" ] && [ -n "$len" ] || return 1
    s=$(dd if="$FW" bs=1 skip="$off" count="$len" 2>/dev/null)
    [ "$s" = "SYN-FW 1.0" ]
}

criterion "five records parsed" count_is 5
criterion "version record at offset 16, length 10" has_rec 1 16 10
criterion "version value decodes to SYN-FW 1.0" version_ok
criterion "signature record is last (type 5, offset 936, length 48)" has_rec 5 936 48
criterion "signature is the final record" sig_last
criterion "records cover the whole file with no gap" covers_file
verdict
