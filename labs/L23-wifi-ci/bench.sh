#!/bin/sh
# bench.sh DIR - run the pipeline of DIR twice.
#
#   $OUT/seeded   DIR/.gitlab-ci.yml on the project as merged (project/), which
#                 holds a regression
#   $OUT/fixed    the same pipeline on DIR/wifi_profile.py
#
# In each: jobs.tsv (stage, job, result), status, job-*.log, *.xml, ci-logs/.
# SPDX-License-Identifier: BSD-3-Clause
. labs/common/env.sh
dir=${1:?usage: bench.sh DIR}
export PYTHONDONTWRITEBYTECODE=1
for run in seeded fixed; do
    w=$OUT/$run
    mkdir -p "$w"
    cp -r "$LAB/project/." "$w/"
    cp "$dir/.gitlab-ci.yml" "$w/"
    [ "$run" = seeded ] || cp "$dir/wifi_profile.py" "$w/"
    echo "== pipeline: $run"
    python3 "$LAB/pipeline.py" "$w" > "$w/jobs.tsv"
    echo $? > "$w/status"
    cat "$w/jobs.tsv"
done
