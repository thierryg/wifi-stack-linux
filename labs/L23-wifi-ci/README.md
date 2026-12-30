# L23. Run Wi-Fi tests in CI

**Goal.** A pipeline runs static checks, unit tests, and behavior tests on simulated radios. A seeded regression slips past the cheap checks; make the pipeline catch it, then fix the product so the pipeline passes.

**Duration.** 30 minutes. **Module.** 24.

## Needs

- Docker and the `wifi-course/lab:7.3` image
- Python 3 with `pytest`, `mac80211_hwsim`, a KVM-capable runner (`/dev/kvm`)
- `pipeline.py` (a small GitLab-CI runner), the project in `project/`

## Steps

Work in `start/`, then run your version in the VM as often as you like:

```sh
labs/common/lab-run.sh L23 start        # your version, then the check
labs/common/lab-run.sh L23              # the reference solution
labs/common/lab-run.sh L23 shell        # a shell in the VM, to explore
```

Results land in `build/labs/L23/`: `run.log` is the output of your script, `check.log` the verdict. `bench.sh` runs the pipeline twice and writes two trees, `build/labs/L23/seeded/` and `build/labs/L23/fixed/`, each with `jobs.tsv` (stage, job, result), `status`, the JUnit reports, and `ci-logs/`.

The product under test is `project/wifi_profile.py`: it turns one JSON profile into a hostapd or wpa_supplicant configuration. It has a seeded regression. The tests are in `project/tests/`:

- `test_profile.py` (the `unit` job): fast, text-only checks. No radio, no root.
- `test_hwsim.py` (the `hwsim` job): real daemons on simulated radios, booted under KVM. `test_management_frames_are_protected` checks what was **negotiated** (`iw ... station dump`, the `MFP:` line), not what was configured.

`pipeline.py` reads `.gitlab-ci.yml` and runs the jobs stage by stage; a failed job stops the stages after it, as on GitLab. The regression is that WPA3 is emitted with management frame protection off, so a station connects but never negotiates PMF. The text-only unit test does not see it; only a real association does.

You edit two files in `start/`.

1. **Add the behavior job to the pipeline.** Edit `start/.gitlab-ci.yml`. The `hwsim` stage and job are missing, so the regression is never run. Add `hwsim` to `stages`, then a job that runs `ci/hwsim.sh` and keeps its evidence even when it fails:

   ```yaml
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

   `tags: [kvm]` sends the job to a runner with `/dev/kvm`, since `ci/hwsim.sh` boots its own kernel with virtme-ng. `when: always` keeps `hwsim.xml` and `ci-logs/` even on failure: a report you lose on red is useless.

2. **Confirm the pipeline now fails.** With the job added, the `seeded` run (the project as delivered) must go red, on the `hwsim` job, on `test_management_frames_are_protected` alone. The `lint` and `unit` jobs still pass: they cannot see the regression.

3. **Fix the product.** Edit `start/wifi_profile.py`. The `policy()` function returns PMF from `profile.get("pmf", 0)`, so every network defaults to PMF off. Make the security level decide it: WPA2 gets PMF optional (1), WPA3 requires PMF (2). WPA3-SAE is not WPA3 without it (Module 19). The reference uses a table:

   ```python
   POLICY = {
       "wpa2": ("WPA-PSK WPA-PSK-SHA256", 1),
       "wpa3": ("SAE", 2),
   }
   ```

4. **Confirm the pipeline passes.** The `fixed` run applies your `start/wifi_profile.py` over the project, and all four behavior tests must pass, with nothing skipped. The `seeded` run keeps using the delivered product, so it stays red: the two runs are what prove the pipeline fails on the regression and passes once it is gone.

## Expected result

The two pipeline runs (`build/labs/L23/seeded/jobs.tsv` and `fixed/jobs.tsv`):

```text
== pipeline: seeded
static	lint	success
unit	unit	success
hwsim	hwsim	failed
== pipeline: fixed
static	lint	success
unit	unit	success
hwsim	hwsim	success
```

The seeded report pins the regression (`seeded/hwsim.xml`): one failure, no errors, in the PMF test.

```text
<testsuite ... tests="4" failures="1" errors="0" skipped="0" ...>
  <testcase ... name="test_management_frames_are_protected">
    <failure ...>assert ['no'] == ['yes']</failure>
  </testcase>
```

Its daemon logs are kept under `seeded/ci-logs/test_management_frames_are_protected*/` (`hostapd.log`, `wpa_supplicant.log`). The fixed report has four tests, all passing, nothing skipped.

## Cleanup

Nothing to undo: the virtual machine disappears with its radios. Delete `build/labs/L23` if you want.

## Going further

- Put the `hwsim` job in its own stage after `unit`, as the reference does, so a broken build never wastes a KVM runner. Why run the cheap checks first?
- The regression is a policy bug that a text test could have caught. Add a case to `test_profile.py` that asserts WPA3 emits `ieee80211w=2`, and watch which job then turns red first.
- `ci/hwsim.sh` fails the job when the kernel log holds a warning. Why is that stricter check worth the noise, and what class of bug does it find (Module 24)?
- Move the suite toward the real hostap `tests/hwsim`. Which of these four tests would you keep as a smoke test for every merge request, and which belong in the nightly run?

::: older
`virtme-ng` and the JUnit fields that `check.sh` reads (`tests`, `failures`, `errors`, `skipped` on `<testsuite>`) are stable here, but older pytest emitted a slightly different JUnit schema. If you port this pipeline, pin the pytest version or read the report your own version writes.
:::
