# L20. Diagnose six injected faults

| | |
|---|---|
| Module | 21, Debugging and observability |
| Duration | 50 minutes, about 8 per fault |
| Needs | Lab VM: two `mac80211_hwsim` radios, and wmediumd for one of the cases |
| Result | The root cause of each fault, with the output that proves it |

## Goal

Six networks, one fault each, in an order nobody knows. For each one, go from the complaint of a user to a root cause that
you can defend with evidence. The method matters more than the speed: symptom, layer, evidence, hypothesis, test.

## The network

```
station: wlan0, root namespace              access point: wlan1, namespace apns
10.42.0.2                                   10.42.0.1, SSID "gateway"
```

You control the station. On the access point you may read, as an administrator would: `ip netns exec apns ...`.

| Where | What |
|---|---|
| `/tmp/wifi/l20/sta.log` | wpa_supplicant, with `-d -t` |
| `/tmp/wifi/l20/ap.log` | hostapd, with `-d -t` |
| `labs/L20-six-faults/faults/` | The injected faults. **Do not read them** before the debriefing |

## Steps

### 1. Open the lab and draw the cases

    labs/common/lab-run.sh L20 shell
    sh $LAB/case.sh shuffle 42              # any number; the same number gives the same order
    sh $LAB/case.sh start A
    sh $LAB/case.sh symptom                 # what the user reports, and two basic commands

### 2. Diagnose by hand

Go from the bottom to the top. Stop at the first layer that is broken: what is above it cannot work.

| Layer | Question | Commands |
|---|---|---|
| Radio | May it transmit? | `rfkill list`, `ip link` |
| Spectrum | Can it see the network? | `iw dev wlan0 scan`, `iw reg get`, `iw phy phy0 channels` |
| Policy | Do both sides accept a common security? | RSN lines of the scan, `grep skip` in `sta.log` |
| Credential | Does the handshake end? | `wpa_cli status`, both logs |
| Medium | How many attempts per frame? | `iw dev wlan0 station dump` before and after a ping |
| Network | Is there an address and a route? | `ip addr`, `ip route get 10.42.0.1` |

Keep a record for each case: the symptom, the layer, one hypothesis, the command that tests it, and its output.

### 3. Turn the method into a script

Complete `start/diagnose.sh`. It gets the name of a file for the evidence, and prints one line: the cause, a tab, and the
key fact. The causes are `rfkill`, `regulatory`, `pmf`, `psk`, `address`, and `medium`. The bench calls it on the six cases
in a new order; it cannot know which fault it faces.

    labs/common/lab-run.sh L20 start        # your diagnose.sh
    labs/common/lab-run.sh L20              # the reference solution

The order changes every day. Give `SEED=N` to `bench.sh` to fix it.

## Expected result

`build/labs/L20/answers.tsv`, from the reference solution on 2026-12-29:

```
@ANSWERS@
```

One symptom, as the user sees it, and the evidence that explains it:

```
@EXAMPLE@
```

The check:

```
@CHECK@
```

`check.sh` compares each answer with the fault that was really injected, then looks for the proof in your evidence file. A
right guess without evidence fails.

## Cleanup

`sh $LAB/case.sh stop` between cases, or leave the shell: the VM is discarded.

## Going further

- Write a seventh fault: an SAE group that only one side accepts (`sae_groups=20` against `sae_groups=19`). Which status
  code does the access point send?
- Inject two faults at once. Which one does a bottom-up method find first, and why is this the useful one?
- Replace the text searches in the logs by events: `wpa_cli -a`, `iw event -t` (Labs L07 and L17).
