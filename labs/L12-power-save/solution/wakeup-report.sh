#!/bin/sh
# wakeup-report.sh LOG - turn an `iw event -t` log into source, time, reason.
#
# The source is "synthetic" when the log says so in a comment, else "measured".
# SPDX-License-Identifier: BSD-3-Clause
set -eu
log=${1:?usage: wakeup-report.sh LOG}
source=measured
! grep -q '^# SYNTHETIC' "$log" || source=synthetic
awk -v src="$source" '
    BEGIN { OFS = "\t"; print "source", "time", "reason" }
    /^#/ { next }
    /WoWLAN wakeup$/ { sub(/:$/, "", $1); time = $1; next }
    /^\t/ && time { sub(/^\t(\* )?/, ""); print src, time, $0; next }
    { time = "" }' "$log"
