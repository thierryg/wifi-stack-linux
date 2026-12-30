#!/bin/sh
# Verify the learner found the overflow and that the fix holds.
# SPDX-License-Identifier: BSD-3-Clause
PATH=/opt/venv/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin
. labs/common/check-lib.sh

TSV="$OUT/audit.tsv"
kv() { awk -v k="$1" '$1==k{print $2; exit}' "$TSV"; }

found_bug()      { [ "$(kv vuln_overflow)" = "yes" ]; }
offset_ok()      { [ "$(kv overflow_offset)" = "64" ]; }
fix_rejects()    { [ "$(kv fixed_rejects_malformed)" = "yes" ]; }
fix_parses()     { [ "$(kv fixed_parses_valid)" = "yes" ]; }
valid_ids_ok()   { [ "$(kv valid_ids)" = "3" ]; }

criterion "vulnerable parser overflows on the malformed frame" found_bug
criterion "overflow located at output offset 64" offset_ok
criterion "fixed parser rejects the malformed frame (no overflow)" fix_rejects
criterion "fixed parser still parses the valid frame" fix_parses
criterion "valid frame yields three elements" valid_ids_ok
verdict
