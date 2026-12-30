#!/bin/sh
# Verify the usbmon-style capture was decoded into labelled messages.
# SPDX-License-Identifier: BSD-3-Clause
PATH=/opt/venv/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin
. labs/common/check-lib.sh

TSV="$OUT/decoded.tsv"

four_msgs()  { [ "$(grep -c '	' "$TSV" 2>/dev/null)" = "4" ]; }
two_cmds()   { [ "$(awk '$6=="command"' "$TSV" | wc -l)" = "2" ]; }
two_events() { [ "$(awk '$6=="event"'   "$TSV" | wc -l)" = "2" ]; }
# first message: OUT, set-channel command (0x04)
first_ok()   { awk 'NR==1{exit !($2=="OUT" && $3=="0x04" && $6=="command")}' "$TSV"; }
# last message: IN, notification 0x12 with sequence bit 15 set
notif_ok()   { awk 'NR==4{exit !($2=="IN" && $3=="0x12" && $5=="0x8000" && $6=="event")}' "$TSV"; }

criterion "four messages decoded" four_msgs
criterion "two commands (bulk OUT)" two_cmds
criterion "two events (bulk IN)" two_events
criterion "first message is OUT set-channel (0x04)" first_ok
criterion "notification 0x12 detected by sequence bit 15" notif_ok
verdict
