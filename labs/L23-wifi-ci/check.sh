#!/bin/sh
# check.sh - L23: the pipeline catches the regression, and only the regression.
# SPDX-License-Identifier: BSD-3-Clause
# shellcheck source=labs/common/check-lib.sh
. labs/common/check-lib.sh
s=$OUT/seeded f=$OUT/fixed
job() { grep -q "	$2	$3\$" "$1/jobs.tsv"; }        # job RUN NAME RESULT
report() { # report FILE FIELD: a counter of the JUnit report
    sed -n "s/.*<testsuite [^>]*$2=\"\([0-9]*\)\".*/\1/p" "$1/hwsim.xml"
}
caught() { # the failed test is the one about management frames, alone
    [ "$(report "$s" failures)" = 1 ] && [ "$(report "$s" errors)" = 0 ] &&
        tr '>' '\n' < "$s/hwsim.xml" | grep -B1 '<failure' | grep -q test_management_frames
}
clean() {
    [ "$(report "$f" tests)" -ge 4 ] && [ "$(report "$f" failures)$(report "$f" errors)" = 00 ] &&
        [ "$(report "$f" skipped)" = 0 ]
}
artifacts() {
    awk '/^[a-z]/ { j = $1 } j == "hwsim:"' "$s/.gitlab-ci.yml" | tee "$OUT/hwsim-job.txt" |
        grep -q 'when: always' && grep -q 'junit: hwsim.xml' "$OUT/hwsim-job.txt" &&
        grep -q 'tags:.*kvm' "$OUT/hwsim-job.txt"
}
criterion "the static and unit jobs do not see the regression" \
    sh -c "grep -q '	unit	success' '$s/jobs.tsv'"
criterion "the pipeline fails on the seeded regression" [ "$(cat "$s/status" 2>/dev/null)" = 1 ]
criterion "the hwsim job is the one that fails" job "$s" hwsim failed
criterion "the failure is the negotiated PMF, not a side effect" caught
criterion "the daemon logs of the failed test are kept" \
    sh -c "ls '$s'/ci-logs/test_management_frames*/hostapd.log"
criterion "the job runs on a KVM runner and keeps its report even on failure" artifacts
criterion "the pipeline passes once the product is fixed" [ "$(cat "$f/status" 2>/dev/null)" = 0 ]
criterion "all behavior tests ran and passed on the fixed product" clean
verdict
