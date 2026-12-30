---
module: 24
title: Testing, fuzzing, CI, and upstreaming
part: VI
minutes: 60
slides: 12
labs: L23
kernel: 7.3
---

## How can a Wi-Fi regression be caught before the field does?

After this module you can:

- place each check at the cheapest level that can find the defect
- run a subset of the hostap hwsim suite in a virtual machine
- write a KUnit test for a parser or a policy function
- build a CI pipeline that keeps usable evidence
- prepare a patch for the wireless trees
- follow one frame through every layer of this course

::: notes
A field failure costs a hundred times more than a failed pipeline. Yet most Wi-Fi products are still validated by a person with a phone who says "it connects".

Two properties make automation possible on Linux. The simulated radio, `mac80211_hwsim`, exercises the real cfg80211, mac80211, and daemon code without hardware. And both hostap and the kernel already ship large test suites that you can run on *your* configuration.

What simulation cannot test is equally important: timing, radio performance, and the firmware. Those need hardware, so the pipeline has levels.

The last part closes the course: how to send a fix upstream, then one frame followed from the application to the air and back, with a reference to the module that explains each step.
:::

## Put each check at the cheapest level that can fail

| Level | Runs in | Finds | Misses |
|---|---|---|---|
| **KUnit** | seconds | parser, policy, arithmetic errors | interaction |
| **hwsim in a VM** | minutes | protocol, locking, daemon regressions | radio, firmware, bus |
| **Hardware in the loop** | hours | firmware, performance, power | unusual environments |
| **Field** | weeks | real access points, interference | anything you do not measure |

- A bug found at one level becomes a test at the level **below**

::: notes
Read the last column first. Each level has a systematic blind spot, and the next one covers it.

hwsim has no airtime, no noise, and no firmware. A throughput number obtained there is meaningless, and a passing suite says nothing about the driver of your chip. But its value for protocol logic is excellent: WPA3 transition, roaming, element parsing, or suspend can be tested without any radio, with full repeatability.

The rule in the last line keeps the pyramid healthy. An association failure with one vendor's AP, found in the field, usually comes from one unusual element. Extract the frame, reproduce it in hwsim with a modified AP, then write a KUnit case for the parser. The field will not have to find it again, and the check takes milliseconds.

Decide who acts on a failure *before* you add a test. An unreliable test that everybody restarts until it passes trains the team to ignore failures. Quarantine it within a day, with an owner and a date.
:::

## The hostap suite runs thousands of tests without a radio

![D56. hwsim test runner](../diagrams/D56-hwsim-test-runner.mmd)

::: notes
The suite is in `tests/hwsim` of the hostap *git* repository, and is not part of the release archives. In December 2026 it contains 127 Python modules, `test_*.py`, each with many functions. A test receives the station and AP objects, drives them over the control interface, and checks events and data.

    cd hostap/tests/hwsim/vm
    echo 'KERNELDIR=/src/linux' > vm-config
    ./vm-run.sh ap_wpa2_psk                 # one test in a VM
    ./parallel-vm.py 8 -f ap_wps sae        # 8 VMs, two modules

`vm-run.sh` boots the kernel under test with the host's root file system mounted read-only, and `inside.sh` prepares temporary directories and starts the runner. Your installation is not modified.

*Evidence for each test*: daemon logs, a capture of the simulated air, `dmesg`, and an optional trace. The runner also fails a test when the kernel log contains a warning, which finds locking problems.

*Coverage*: `--codecov` collects data for the daemons and the kernel (with `CONFIG_GCOV_KERNEL`). *Speed*: according to its README, User Mode Linux with time travel runs about 3200 tests in under 5 minutes on a 24-core machine, since timeouts take no real time.

Use a subset for each merge request, the full suite at night. Keep the list of expected failures in version control, with a reason for each.
:::

## KUnit tests the function, without an interface or a device

```c
/* net/mac80211/tests/mfp.c, 7.3, abridged */
	{
		.desc = "public action: drop unicast with MFP",
		.stype = IEEE80211_STYPE_ACTION,
		.category = WLAN_CATEGORY_PUBLIC,
		.action = WLAN_PUB_ACTION_DSE_ENABLEMENT,
		.unicast = true,
		.sta = true,
		.mfp = true,
		.result = RX_DROP_U_UNPROT_DUAL,
	},
/* ... */
	KUNIT_EXPECT_EQ(test,
			(__force u32)ieee80211_drop_unencrypted_mgmt(&rx),
			(__force u32)params->result);
```

```sh
./tools/testing/kunit/kunit.py run --kunitconfig=net/mac80211/tests 'mac80211*'
```

::: notes
The case reads like the specification: an unencrypted, unicast public action frame from a station with management frame protection must be dropped, with *this* reason. The loop builds the frame, calls the function, and compares.

Suites in 7.3: cfg80211 covers channel definitions, element defragmentation and generation, BSS handling, and 6 GHz scanning. mac80211 covers channel mode selection, element parsing, frame protection, S1G TIM, transmit power envelopes, and TID-to-link mapping. iwlwifi has its own, for example link selection and the reorder buffer.

Two techniques help. `VISIBLE_IF_MAC80211_KUNIT` keeps a function static in normal builds and visible to the tests. A static stub replaces a call with side effects during a test (`KUNIT_STATIC_STUB_REDIRECT`).

What to test first in your own driver: functions that take bytes from the firmware or the air and return a structure. They are pure, easy to call, and dangerous. Include truncated input for each length from zero to the full size.

`kunit.py` runs under User Mode Linux by default. If the directory has no `.kunitconfig`, give the options with `--kconfig_add CONFIG_MAC80211_KUNIT_TEST=y` and its dependencies.
:::

## Fuzz every parser that the air can reach

| Target | Tool | Entry |
|---|---|---|
| nl80211 and received frames | syzkaller | `syz_80211_inject_frame`, `syz_80211_join_ibss` |
| Daemon parsers | libFuzzer, AFL | hostap `tests/fuzzing/*` |
| Kernel parsers | KUnit with a corpus | your own cases |

- **Without a sanitizer, a fuzzer finds only crashes**: KASAN, UBSAN, KMSAN; ASan
- Each finding: minimize, fix, add to the regression corpus

::: security
Frame parsing happens *before* authentication. A defect there is reachable by anyone within radio range.
:::

::: notes
syzkaller creates its radios with `mac80211_hwsim` through its netlink interface, then injects frames into a virtual station. It also covers the nl80211 commands themselves, including sequences that no daemon would send. Its dashboard for the upstream kernel is public, so look there before you start.

hostap has about two dozen fuzzers: management frames received by an AP, EAPOL-Key on both sides, SAE, PASN, WNM, multi-link elements, NAN, EAP methods, X.509, and TLS. Build and run:

    cd hostap/tests/fuzzing/ap-mgmt
    make LIBFUZZER=y
    ./ap-mgmt corpus

In CI, give each fuzzer ten minutes on a merge request with the existing corpus, which acts as a regression test, and hours at night to explore. Save the corpus as an artifact between runs, or each night starts from zero.

Fuzz *your* configuration. Vendor elements, a patched parser, or an unusual build option is exactly what the upstream fuzzing does not see.

Handle a finding in code that you did not write as a vulnerability until proven otherwise: report it privately to the maintainers (for the kernel, the process in `Documentation/process/security-bugs.rst`), and do not attach the reproducer to a public issue. Module 20 covers the surface, this slide the method.
:::

## A pipeline must leave evidence when it fails

![D55. CI pipeline](../diagrams/D55-ci-pipeline.mmd)

::: notes
A failed job sends its evidence back to the author, who fixes and pushes again. The slow stages run each night.

Minimal GitLab example, to adapt. `/dev/kvm` must be available to the runner; emulation works but is many times slower.

    stages: [build, unit, vm, scan]
    default:
      image: registry.example.com/wifi-lab:7.3
      interruptible: true
    build:
      stage: build
      parallel:
        matrix: [{KERNEL: ["6.12", "7.3"]}]
      script:
        - ./ci/build.sh "$KERNEL" W=1
        - ./linux/scripts/checkpatch.pl --strict -g HEAD
    hwsim:
      stage: vm
      tags: [kvm]
      timeout: 20m
      script:
        - ./ci/hwsim.sh --junit out/report.xml
      artifacts:
        when: always
        expire_in: 2 weeks
        paths: [out/]
        reports: {junit: out/report.xml}

The names under `ci/` are placeholders for your scripts.

*Points that matter*: pin the image by digest. Test the oldest and the newest kernel that you support. Use `when: always`, because artifacts are needed when the job fails. Fail on any `WARNING`, `BUG`, or lockdep report in `dmesg`, even if the test passed.

*Security jobs*: SBOM generation, CVE matching for kernel, daemons, and firmware, license check, and secret scanning. Captures and logs may hold keys: use only test credentials in CI, and set an expiry date for artifacts.

A pipeline that has never failed is unproven. Lab L23 seeds a regression to check exactly this.
:::

## A hardware farm tests what simulation cannot

| Element | Purpose |
|---|---|
| Shielded box per device | isolates tests from each other |
| Programmable attenuator | range, roaming, without moving anything |
| Reference APs, frozen firmware | separates your change from theirs |
| Reference client, known good | detects a failed bench |
| Power switch and serial console | recovery, boot test |
| Wired control network | the link under test is never the control path |

- Limits come from history: alert on a **change**, not on an absolute number

::: notes
Start small: one box, two devices, one attenuator, one AP. The value comes from running every night for a year, not from the number of devices.

*A bench self-test before each run*: the reference client must reach its usual rate and signal. If it does not, mark the run as "bench failed", not "product failed". Loose connectors are the most frequent cause of false alarms.

*A useful nightly set*: 100 reboots with association time, throughput in both directions at three attenuations, a roam between two APs by exchanging attenuations, 50 suspend and resume cycles with wake-up, a channel switch, a firmware crash with recovery, and 8 hours of traffic with memory tracking.

*AP diversity.* Interoperability defects appear with particular chipsets. Choose the reference APs by chipset vendor, not by brand, and add the AP model of each field incident.

*Statistics*: keep all results. With ten nightly values you know the spread, and an alert at three standard deviations, or a change-point detection, produces few false alarms.

*Legal*: a shielded box permits tests on all channels and with radar signals. Outside a box, the bench is a transmitter like any other and follows the rules of the country.
:::

## A wireless patch goes to one list, with one prefix

```text
Subject: [PATCH wireless] wifi: mac80211: fix foo on bar

Explain the problem: who sees it, when, and why it happens.
Then explain why this change is the right solution.

Fixes: 9415af7f306b ("iwlwifi: mvm: support new binding API")
Signed-off-by: Your Name <you@example.com>
```

| Tree | For |
|---|---|
| `wireless` | fixes for the current release |
| `wireless-next` | features and cleanups |

- List: `linux-wireless@vger.kernel.org`; state in patchwork

::: notes
Adapted from the submission guide on wireless.docs.kernel.org, which also gives this `Fixes:` example. Use your own commit, with at least 12 characters of its hash. cfg80211, mac80211, and the wireless drivers directory are maintained by Johannes Berg according to `MAINTAINERS` in 7.3; individual drivers have their own maintainers and trees.

*Preparation*

    git format-patch -v2 --cover-letter --base=auto wireless-next/main
    ./scripts/checkpatch.pl --strict *.patch
    ./scripts/get_maintainer.pl *.patch
    git send-email --to=linux-wireless@vger.kernel.org *.patch

Before sending: each patch compiles alone, no new `W=1` or sparse warnings, kernel documentation is updated for new nl80211 attributes, hwsim or KUnit tests are present, and the user of a new interface exists. A new UAPI without a driver and an open user space implementation is normally refused.

*Series*: a cover letter describes the goal, and a change log below the `---` line says what differs between versions. Wait at least 24 hours before a new version, answer each review comment, and carry the review tags forward.

*Why upstream?* Each out-of-tree patch is paid for again at each kernel update. Module 23 showed the cost over five years.

::: security
A fix for an exploitable defect does not start on a public list. Contact the maintainers and the kernel security team first.
:::
:::

## Synthesis: one frame crosses every layer of the course

| Stage | What happens to a `send()` | Modules |
|-----|--------------|---|
| Socket, IP | segment, route, no qdisc (`noqueue`) | 5, 22 |
| mac80211 | station lookup, port check, TXQ, FQ-CoDel, AQL | 7, 8, 10 |
| Driver, bus | pull, descriptor, DMA or SDIO transfer | 16, 17, 23 |
| Firmware, PHY | rate, A-MPDU, encryption, link choice | 2, 11, 12 |
| **Air** | contention, preamble, data, Block Ack | 2, 3, 14 |
| Peer receive path | reorder, decrypt, replay check, drop or deliver | 9, 19 |
| Return | TX status: AQL, rate control, counters | 8, 11, 21 |

::: notes
Tell it as a story, on an open station connected with WPA3. Ask participants to name the function or the file before you do.

1. *An application writes 100 bytes.* The socket builds an skb, the route selects `wlan0`, and the device has headroom for the 802.11 header. The interface has no qdisc of its own; mac80211 does the queueing (Modules 5, 8).
2. *`ieee80211_subif_start_xmit()`* finds the station, verifies that the port is authorized, and maps the DSCP value to a TID (Modules 7, 10). Until the daemon has completed the SAE and 4-way handshakes, only EAPOL passes (Modules 18, 19).
3. *The frame waits* in the flow queue of its TID. `drv_wake_tx_queue` notifies the driver, and AQL decides how many microseconds may wait below (Module 10).
4. *`ieee80211_tx_dequeue()`* gives the frame to the driver: header, sequence number, key. Or the offload path leaves this work to the device (Module 8).
5. *The driver* writes a descriptor and rings a doorbell, or sends SDIO blocks. The device is awake because runtime power management said so (Modules 13, 16, 17, 23).
6. *The firmware* aggregates it with its neighbors, selects rate and link, assigns a packet number, and waits for its turn. The regulatory limits, prepared long before, bound its power and channel (Modules 11, 12, 14).
7. *On the air* it costs a preamble, some microseconds, and a Block Ack. A monitor would show it, encrypted (Modules 2, 3, 21).
8. *The peer* checks the FCS, decrypts, reorders, detects replays, removes the header, and delivers to IP. Every check can drop the frame, with a reason (Module 9). Before authentication, the same parsers read hostile input (Module 20).
9. *The status returns.* It frees airtime budget and socket memory, so the next frame can go. It also feeds rate control and the counters that you read when something fails (Modules 8, 11, 21).

If the peer is an access point, it then forwards the frame, perhaps in hardware (Modules 15, 22). The complete journey takes about a millisecond on a quiet network. You can now stop it at any step and look.
:::

## Source walk: read a test before you write one

| Read | Question to answer |
|---|---|
| `net/mac80211/tests/mfp.c` | How does the test build a received frame? |
| `net/wireless/tests/scan.c` | Which part of cfg80211 is replaced? |
| `tests/hwsim/test_sae.py` | How does a test force an SAE group? |
| `tests/hwsim/run-tests.py` | What makes a passing test fail afterward? |
| `mac80211_hwsim.c`, module parameters | How do you get MLO radios, or two radios in one wiphy? |

::: notes
Ten minutes. Tests are the best documentation of intended behavior, because they are executed. Someone who wonders "what should happen if the AP sends this?" often finds the answer in the name of a test.

Hints: the protection test allocates an skb, places a `struct ieee80211_rx_status` in its control block, and fills only the fields that the function reads. The scan tests use a wiphy created by helper functions in `tests/util.c`, without a device. In hwsim, test programs set daemon parameters such as `sae_groups` through the control interface, which is the same interface that your product can use (Module 18).

The runner examines the kernel log after each test, so a test whose steps all succeed still fails if the kernel printed a warning.

For the last question: `mlo=1` gives MLO-capable radios, `multi_radio=1` presents several radios in one wiphy, and `radios=N` sets how many are created at load time.
:::

## Common mistakes

- Measuring throughput on simulated radios
- Rerunning a flaky test until it passes
- Discarding logs when a job fails
- Testing only the newest kernel
- Fuzzing without a sanitizer, or without saving the corpus
- Sending a fix to a vendor and not to the upstream list
- Mixing a fix, a cleanup, and a feature in one patch

::: notes
Lab L23 follows (30 minutes, virtual machine). Participants run a small pipeline with a build stage, simulated-radio tests, and artifacts. A regression has been seeded. They must obtain a *failed* pipeline that points to the cause, fix it, and obtain a passing one. The most important question is not "did it fail?" but "could a colleague find the reason from the artifacts alone?".

As a final exercise for the course, ask each participant to write down one Wi-Fi defect from their own product, the level of the pyramid that should have found it, and the test that they will add next week. Collect them: they are the best evaluation of the training.
:::

## Summary and review questions

Test at the cheapest level, keep the evidence, and send the fix upstream.

1. Which defects can hwsim never find?
2. A field bug comes from a malformed element. Where does its test go?
3. Why must CI fail on a kernel warning in a test that passed?
4. Your fix concerns the current release. Which tree, and which tag?
5. In the synthesis, which step first sees attacker-controlled bytes?
6. Your ping does not leave the host. Name three observation points, in order.

::: notes
**Answers**

1. Those in the firmware, the bus, the radio, and real timing: throughput, power, interference, calibration, and driver defects in general.
2. In KUnit, as a case for the parser with the exact bytes. Add an hwsim test if the interaction with the daemon also matters.
3. A warning often shows a locking or lifetime error that did not cause damage *this time*. The next run, or a customer, will not be as lucky.
4. The `wireless` tree, with `[PATCH wireless]`, the prefix `wifi:`, and a `Fixes:` tag that names the commit that introduced the defect.
5. The receive path, step 8: the frame is parsed before any authentication. In fact the firmware sees the bytes even earlier, which is why its updates matter.
6. For example: the station's `authorized` flag, the queue state with `aqm` and `queues` in debugfs, and the `mac80211:drv_wake_tx_queue` event. If the queue holds a backlog and the event is missing, mac80211 is the suspect. Then come the driver's events and TX status, and finally an air capture. The order follows the frame.
:::
