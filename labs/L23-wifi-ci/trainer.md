# L23 trainer notes

**Timing.** 5 minutes to read `pipeline.py` and the two jobs that already exist, 10 to add the `hwsim` job and confirm the pipeline goes red, 10 to fix `wifi_profile.py`, 5 to confirm green and read the two reports.

## Answers

Two files change in `start/`. The reference copies are in `solution/`.

**`start/.gitlab-ci.yml`** (criteria 2, 3, 4, 5, 6): add the `hwsim` stage and job. Without it the regression is never run, so the pipeline passes while the product is broken.

```yaml
stages: [static, unit, hwsim]

hwsim:
  stage: hwsim
  tags: [kvm]
  timeout: 15 minutes
  script:
    - ci/hwsim.sh
  artifacts:
    when: always
    expire_in: 1 week
    paths: [ci-logs/]
    reports:
      junit: hwsim.xml
```

`artifacts()` in the check reads this file (as copied into `seeded/`) and requires three things in the `hwsim` job: `when: always`, `junit: hwsim.xml`, and `tags: ... kvm`. All three are above.

**`start/wifi_profile.py`** (criteria 7, 8): make the policy set PMF per security level instead of defaulting it off.

```python
POLICY = {
    "wpa2": ("WPA-PSK WPA-PSK-SHA256", 1),
    "wpa3": ("SAE", 2),
}

def policy(profile):
    return POLICY[profile["security"]]
```

The delivered `policy()` returns `AKM[...]`, `profile.get("pmf", 0)`, so WPA3 is emitted with `ieee80211w=0`. The station still associates over SAE, but no PMF is negotiated, and `test_management_frames_are_protected` sees `MFP: no`.

| Criterion | Where it is proven |
|---|---|
| Static and unit jobs do not see the regression | `seeded/jobs.tsv`: `unit success` (text tests pass with the bug) |
| Pipeline fails on the seeded regression | `seeded/status` is 1 (the `hwsim` job you added fails) |
| The hwsim job is the one that fails | `seeded/jobs.tsv`: `hwsim ... failed` |
| The failure is negotiated PMF, not a side effect | `seeded/hwsim.xml`: `failures=1`, `errors=0`, failing test is `test_management_frames` |
| The daemon logs of the failed test are kept | `seeded/ci-logs/test_management_frames_are_protected*/hostapd.log` |
| Job runs on a KVM runner, keeps its report on failure | `seeded/.gitlab-ci.yml`: `when: always`, `junit: hwsim.xml`, `tags: kvm` |
| Pipeline passes once the product is fixed | `fixed/status` is 0 |
| All behavior tests ran and passed on the fixed product | `fixed/hwsim.xml`: `tests>=4`, `failures+errors=0`, `skipped=0` |

Why two files and not one: fixing only the product leaves the pipeline with no `hwsim` job, so it was never catching anything; adding only the job turns the pipeline red but never green. The lab is both, and the `seeded`/`fixed` pair is what proves the pipeline discriminates.

## Usual failures

- **Fixed only `wifi_profile.py`.** The pipeline stays green on the broken product too, because the `hwsim` job is still missing. Criteria 2 to 6 fail.
- **Added the job, forgot `when: always`.** The report and logs vanish on the red run, so criteria 5 and 6 fail even though the job ran. A CI report you lose on failure is the one you needed.
- **Missing `tags: [kvm]`.** `artifacts()` checks for it. `ci/hwsim.sh` boots a kernel; without KVM it is very slow, and the runner must be the one with `/dev/kvm`.
- **Forgot to add `hwsim` to `stages`.** `pipeline.py` runs stages in the order of the `stages` list; a job whose stage is not listed never runs.
- **Set `ieee80211w=1` for WPA3.** Optional is not required. SAE needs 2; with 1 a station may still connect without protection, and the negotiated-PMF test can stay red.
- **Edited the files in `solution/` or `project/`.** The `start` run reads `start/` for both the pipeline file and the product; `project/` is the fixed baseline the bench copies in first.

## Going further

- **Cheap checks first.** `lint` and `unit` run in seconds and need no KVM; the `hwsim` job is minutes and ties up a scarce runner. Running them first means a typo never books the expensive machine.
- **A text test for the policy.** Asserting WPA3 emits `ieee80211w=2` in `test_profile.py` moves the catch to the `unit` job, which fails in the `unit` stage and stops the pipeline before `hwsim`. A bug caught at the cheapest level that can fail is the rule of Module 24.
- **Warnings as failures.** `ci/hwsim.sh` checks the kernel log, which finds locking and use-after-free problems that no assertion would. The noise is worth the lockdep and KASAN splats it surfaces.
- **Smoke versus nightly.** `test_connects_and_passes_traffic` and `test_management_frames_are_protected` make a good per-merge smoke set; longer roaming and negative-path tests belong in the nightly run.

The check stores no digests; it reads the two JUnit reports and the two `jobs.tsv` files directly. As delivered, `start/` passes two of the eight criteria: the `unit` job passes (criterion 1), and "pipeline passes once fixed" passes vacuously (criterion 7), because with no `hwsim` job the fixed run only runs `lint` and `unit`. Every criterion that depends on the `hwsim` job fails until you add it.
