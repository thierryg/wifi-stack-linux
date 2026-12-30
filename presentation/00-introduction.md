---
title: Introduction
---

## One frame, every layer

A `ping` crosses about ten components between two Linux machines on Wi-Fi: application, IP stack, mac80211, driver, bus, firmware, and air, then the same in reverse.

This course follows that frame. By the end, you can stop it at any point, name the code that holds it, and say what an attacker could do there.

::: notes
The course is for engineers who already work on Linux: embedded, security, and DevSecOps. It assumes C, kernel modules, and general networking. It assumes no knowledge of 802.11.

Three habits come back in every module. *Name the owner*: which component takes this decision? *Show the evidence*: which trace, capture, or counter proves it? *Give the version*: since which kernel is that true?

Start with a round of introductions that asks one question: "What is the last Wi-Fi problem you could not explain?" Write the answers down. Come back to them in Module 21.
:::

## Six parts, five days, twenty-three labs

| Part | Theme | Modules | Day |
|---|---|---|---|
| I | Foundations | 1-4 | 1 |
| II | Core kernel internals | 5-9 | 1-2 |
| III | Advanced MAC features | 10-15 | 3 |
| IV | Drivers and firmware | 16-17 | 4 |
| V | User space and security | 18-20 | 4-5 |
| VI | Engineering and production | 21-24 | 5 |

::: notes
Shorter tracks exist: three days for kernel and driver work, two days for security and DevSecOps, two days for product integration, and a one-hour talk. The trainer guide gives their timing.

Modules can be read alone, but the vocabulary of Modules 1, 3, and 5 is used everywhere.
:::

## The labs need no radio

- A virtual machine, a debug kernel, and `mac80211_hwsim`, the simulated radio driver
- Real cfg80211, mac80211, hostapd, and wpa_supplicant; simulated air
- `labs/common/lab-run.sh L04` runs a lab's solution and its check
- Four labs have a hardware version: L10, L12, L21, and L22

::: security
Capturing or disturbing networks that you do not own is illegal in most countries. Labs that send disruptive frames run on simulated radios only.
:::

::: notes
Everything above the driver is the production code. What the simulation cannot show is physics: rates, signal levels, interference, power consumption, and firmware behavior. Module 4 gives the exact boundary. Results that depend on physics are labeled as synthetic wherever they appear.

Check the installation before the first break. A participant without hardware virtualization can still run the labs, but each VM start becomes slow.
:::

## Conventions

- Reference kernel: Linux 7.3. Oldest covered: 6.1. Newest: 7.4
- Colors follow layers: green for user space, blue for kernel, yellow for driver, orange for firmware, purple for air
- *Stable UAPI*, *in-kernel API*, and *debug only* say what you may rely on

::: older
This callout gives the difference with earlier releases.
:::

::: pitfall
This one marks an error that has cost someone a day.
:::

::: notes
Code excerpts name their file and version. They are abridged, and the full function is always worth opening beside the slide.

In the handbook, these notes are the body text. In the slides, they are left out.
:::
