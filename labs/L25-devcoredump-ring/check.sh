#!/bin/sh
# Verify the learner recovered the error table and the last ring commands.
# SPDX-License-Identifier: BSD-3-Clause
PATH=/opt/venv/bin:/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin
. labs/common/check-lib.sh

ERR="$OUT/error.tsv"
CMD="$OUT/commands.tsv"

error_code_ok() { [ "$(awk 'NR==1{print $1}' "$ERR")" = "0xDEAD" ]; }
error_line_ok() { [ "$(awk 'NR==1{print $2}' "$ERR")" = "742" ]; }
four_commands() { [ "$(grep -c '	' "$CMD" 2>/dev/null)" = "4" ]; }
# the in-flight commands are slots 6,7,0,1 in that order (ring wraparound)
order_ok() {
    [ "$(awk '{printf "%s ", $1}' "$CMD")" = "6 7 0 1 " ]
}
# the newest command (slot 1) has opcode 0x11
newest_ok() {
    [ "$(awk 'END{print $2}' "$CMD")" = "0x11" ]
}

criterion "error code recovered (0xDEAD)" error_code_ok
criterion "error line recovered (742)" error_line_ok
criterion "four in-flight commands recovered" four_commands
criterion "ring walked with wraparound: slots 6 7 0 1" order_ok
criterion "newest command opcode is 0x11" newest_ok
verdict
