#!/usr/bin/env python3
"""pipeline.py DIRECTORY - run DIRECTORY/.gitlab-ci.yml on this machine.

Reads the subset of the format that this lab uses: `stages: [a, b]`, and per job
`stage`, a `script` list, and `variables`. Jobs run stage by stage; as on GitLab,
a failed job stops the stages after its own. It ignores images, tags, and
artifacts. Prints one line per job; exit status 1 if the pipeline failed.
SPDX-License-Identifier: BSD-3-Clause
"""
import os
import pathlib
import re
import subprocess
import sys

RESERVED = {"default", "stages", "variables", "workflow", "include"}


def load(path):
    """Return (stages, {job: {"stage", "script", "variables"}})."""
    stages, jobs, job, key = [], {}, None, None
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        if match := re.match(r"stages:\s*\[(.*)\]", line):
            stages = [s.strip() for s in match[1].split(",")]
        elif match := re.match(r"([\w.-]+):", line):
            job = None
            if match[1] not in RESERVED:
                job = jobs[match[1]] = {"stage": "test", "script": [], "variables": {}}
        elif job is None:
            continue
        elif match := re.match(r"  ([\w-]+):\s*(.*)", line):
            key = match[1]
            if key == "stage":
                job["stage"] = match[2]
        elif key == "script" and (match := re.match(r"\s+- (.*)", line)):
            job["script"].append(match[1])
        elif key == "variables" and (match := re.match(r"    (\w+):\s*(.*)", line)):
            job["variables"][match[1]] = match[2].strip("\"'")
    return stages, jobs


def main():
    root = pathlib.Path(sys.argv[1]).resolve()
    stages, jobs = load(root / ".gitlab-ci.yml")
    failed = False
    for stage in stages:
        for name, job in jobs.items():
            if job["stage"] != stage:
                continue
            if failed:
                print(f"{stage}\t{name}\tskipped", flush=True)
                continue
            log = root / f"job-{name}.log"
            with open(log, "w", encoding="utf-8") as out:
                code = subprocess.run(["sh", "-ec", "\n".join(job["script"])], cwd=root,
                                      env={**os.environ, **job["variables"]},
                                      stdout=out, stderr=out, check=False).returncode
            print(f"{stage}\t{name}\t{'failed' if code else 'success'}", flush=True)
            job["failed"] = bool(code)
        failed = failed or any(job.get("failed") for job in jobs.values())
    sys.exit(failed)


if __name__ == "__main__":
    main()
