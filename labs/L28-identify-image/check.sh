#!/bin/sh
# Verify the learner identified the image and recovered the dispatch table.
# SPDX-License-Identifier: BSD-3-Clause
PATH=/opt/venv/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin
. labs/common/check-lib.sh

TSV="$OUT/image.tsv"
kv() { awk -v k="$1" '$1==k{print $2; exit}' "$TSV"; }

entry_ok()     { [ "$(kv entry)" = "0x08000100" ]; }
load_ok()      { [ "$(kv load_addr)" = "0x08000000" ]; }
reset_ok()     { [ "$(kv reset_vector)" = "0x08000101" ]; }
count_ok()     { [ "$(kv dispatch_count)" = "3" ]; }
disp_rows()    { [ "$(awk '$1=="disp"' "$TSV" | wc -l)" = "3" ]; }
# the air-facing handler opcode 0x12 maps to 0x08000280
handler_ok()   { awk '$1=="disp" && $2=="0x12" && $3=="0x08000280"{f=1} END{exit !f}' "$TSV"; }

criterion "reset vector read (0x08000101)" reset_ok
criterion "entry point = reset vector without Thumb bit (0x08000100)" entry_ok
criterion "load address = page base (0x08000000)" load_ok
criterion "dispatch table has three entries" count_ok
criterion "three dispatch rows written" disp_rows
criterion "opcode 0x12 maps to handler 0x08000280" handler_ok
verdict
