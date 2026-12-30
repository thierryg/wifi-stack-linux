# Trainer guide

## Before the course

- [ ] Build the lab image once per machine or push it to a local registry: `make course-image`. Allow 30 to 60 minutes and 25 GB of free disk.
- [ ] Run `make course-labs` on the machine that participants will use.
- [ ] Check `/dev/kvm`. Without it, multiply VM start times by about ten.
- [ ] Print the glossary (Appendix A) and the command cheat sheet (Appendix C).
- [ ] For the hardware labs: one adapter per pair, a shielded box or attenuators, and a reference access point you own.

## Five-day timing

Seven teaching hours a day. Times include labs, not breaks.

| Day | Modules | Minutes | Labs |
|---|---|---|---|
| 1 | 1, 2, 3, 4, 5 | 420 | L01-L05 |
| 2 | 6, 7, 8, 9 | 420 | L06-L09 |
| 3 | 10, 11, 12, 13, 14, 15 | 420 | L10-L14 |
| 4 | 16, 17, 18, 19 | 420 | L15-L18 |
| 5 | 20, 21, 22, 23, 24 | 420 | L19-L23 |

The reserve is in the labs: each has a "going further" section to skip when time is short. Never skip Modules 1, 3, or 5.

## Shorter tracks

| Track | Day | Modules | Labs kept |
|---|---|---|---|
| Kernel and driver (3 days) | 1 | 1, 3, 4, 5 | L03, L04, L05 |
| | 2 | 6, 7, 8, 9 | L06, L07, L08 |
| | 3 | 12, 16, 17, 21 | L11, L16 or L15 |
| Security and DevSecOps (2 days) | 1 | 1, 3, 4, 6 | L03, L04 |
| | 2 | 18, 19, 20, 24 | L18, L19, L23 |
| Embedded integration (2 days) | 1 | 1, 4, 13, 14, 16 | L04, L13 |
| | 2 | 18, 21, 22, 23 | L20 (three faults), L22 |

Build the matching slides with `tools/docker-pdf.sh --track kernel` (or `security`, `embedded`).

## The one-hour talk

`--track talk` keeps the slides tagged `{.talk}` in Modules 1, 5, 8, 12, and 20. Plan two minutes per slide and ten minutes for questions.

| Minutes | Content |
|---|---|
| 0-10 | Module 1: who decides what |
| 10-18 | Module 5: the objects |
| 18-31 | Module 8: a frame goes down the stack |
| 31-41 | Module 12: several links, one connection |
| 41-50 | Module 20: what an attacker can reach |
| 50-60 | Questions |

## Teaching notes

- **Show, then explain.** Start the source walks from a trace that participants have just recorded.
- **Ask for the owner.** When someone says "Wi-Fi disconnected", ask which component decided it.
- **Lab checks are not grades.** `check.sh` proves that the result exists. The question "why does it work?" is yours to ask.
- **Say what is simulated.** Any rate, signal, or power figure from `mac80211_hwsim` is not a measurement.

## Usual problems

| Symptom | Cause | Remedy |
|---|---|---|
| Lab run is very slow | No `/dev/kvm` | Enable virtualization, or nested virtualization |
| `the VM produced no check` | VM ran out of memory or time | `VM_MEM=3G LAB_TIMEOUT=600 labs/common/lab-run.sh L05` |
| Bind mount errors | Repository on sshfs or autofs | None needed: the scripts stream files with `tar` |
| `check.sh` fails after a manual run | Results in another directory | Set `OUT` to the lab's result directory |

## Changing the course

Read [AUTHORING.md](AUTHORING.md), then run `make course-check`.
