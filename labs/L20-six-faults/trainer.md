# L20. Trainer notes

## Injecting blindly

    labs/common/lab-run.sh L20 shell
    sh $LAB/case.sh shuffle 7        # the key goes to $OUT/key.tsv, letter and fault number
    sh $LAB/case.sh start C          # C to F: learners only see the letter
    sh $LAB/case.sh start 4          # or a known fault, by number

| Fault | Cause | Injection | Symptom | Decisive evidence |
|---|---|---|---|---|
| 1 | `psk` | One letter differs in the passphrase | Scans, never completes | `invalid MIC in msg 2/4` on the AP |
| 2 | `regulatory` | AP on channel 13, then `iw reg set US` | Network absent from the scan | `iw phy`: `[13] (disabled)` |
| 3 | `pmf` | AP requires PMF, station disables it | Network visible, no attempt | `skip RSN IE - no mgmt frame protection enabled but AP requires it` |
| 4 | `rfkill` | Soft block on the station radio only | Interface down | `Soft blocked: yes` |
| 5 | `address` | 10.24.0.2 instead of 10.42.0.2 | Connected, no traffic | `ip route get`: unreachable |
| 6 | `medium` | wmediumd, 5 dB of signal-to-noise ratio | Connected, slow | Retries for most frames, weak signal |

`solution/` has one probe per cause; `diagnose.sh` calls them from the lowest layer up.

| Phase | Minutes |
|---|---|
| Presentation, first case together | 10 |
| Five cases in pairs | 30 |
| Debriefing with the key | 10 |

## Usual failures

| Symptom | Cause |
|---|---|
| Fault 1 reported as `medium` | "Deauthenticated" was read as a radio problem. Ask what both logs say about message 2/4 |
| Fault 2 reported as "the AP is down" | The learner trusted the scan. Ask on which channels the station scanned. Note: after about 60 seconds, the kernel really stops this AP, because both radios share one regulatory domain. Restart the case |
| Fault 3 reported as `psk` | Nothing was ever sent: there is no authentication frame in either log |
| Fault 5 found after ten minutes of radio work | The method was skipped: `wpa_state=COMPLETED` ends the Wi-Fi part |
| Fault 6 reported as "no fault" | Ping has no loss: retries hide the problem. This is why the counters matter |

## Answers

- **Two faults at once.** Bottom-up finds the lowest one. It hides the others: fix it, then test again.
- **SAE group mismatch.** The AP rejects the commit with status code 77 (`WLAN_STATUS_FINITE_CYCLIC_GROUP_NOT_SUPPORTED`).
  wpa_supplicant then tries its next group, and gives up when none is left.

## Details worth knowing

- wmediumd needs 5 GHz (it only knows the 802.11a rates), and the `42:` address of each radio. After a scan,
  `mac80211_hwsim_sw_scan_complete()` tells wmediumd to forget the `02:` address of the station, which then no longer
  gets unicast frames. `case.sh` sets the `42:` addresses for this reason.
- The faults act on simulated radios only. On hardware, fault 6 needs an attenuator.
