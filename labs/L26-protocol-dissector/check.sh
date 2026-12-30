#!/bin/sh
# Verify the dissector labelled the synthetic protocol correctly.
# SPDX-License-Identifier: BSD-3-Clause
PATH=/opt/venv/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin
. labs/common/check-lib.sh

TSV="$OUT/frames.tsv"

seven_frames() { [ "$(grep -c '	' "$TSV" 2>/dev/null)" = "7" ]; }
commands_count() { [ "$(awk '$6=="command"' "$TSV" | wc -l)" = "4" ]; }
events_count()   { [ "$(awk '$6=="event"'   "$TSV" | wc -l)" = "3" ]; }
# idx 0: set-channel command, channel 36 recovered as param
first_cmd_ok() {
    awk 'NR==1{exit !($3=="0x04" && $4=="0x01" && $6=="command" && $7=="36")}' "$TSV"
}
# the differential pair: idx 2 differs only in the param (channel 40)
diff_ok() {
    awk 'NR==3{exit !($3=="0x04" && $6=="command" && $7=="40")}' "$TSV"
}
# idx 1 is an event with bit 15 set in seq
event_bit_ok() {
    awk 'NR==2{exit !($6=="event" && $5=="0x8001")}' "$TSV"
}
# the undocumented opcode 0x7F is present as a command
undocumented_ok() {
    awk '$3=="0x7F" && $6=="command" {f=1} END{exit !f}' "$TSV"
}

criterion "seven frames dissected" seven_frames
criterion "four commands labelled" commands_count
criterion "three events labelled" events_count
criterion "first frame is set-channel, param 36 recovered" first_cmd_ok
criterion "differential pair: second set-channel param is 40" diff_ok
criterion "event detected by the sequence bit 15 (0x8001)" event_bit_ok
criterion "undocumented opcode 0x7F found" undocumented_ok
verdict
