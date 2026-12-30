# L19. Trainer notes

| Step | Minutes |
|---|---|
| Audit and priorities | 8 |
| Radio side | 8 |
| Configuration | 5 |
| Sandbox | 12 |
| Proof and discussion | 7 |

One bench run takes about a minute on an idle host with KVM.

## Usual failures

| Symptom | Cause |
|---|---|
| Modern station stays in `SCANNING` after hardening | `sae_pwe=1` on the AP, and a station limited to `sae_pwe=0`. The bench station uses 2; real stations need a check |
| Unit fails: `Could not open configuration file` | `DynamicUser=` without `LoadCredential=`, or the file made world-readable to "fix" it, which control C5 then reports |
| Unit fails, nothing in the hostapd log | A system call was denied. Look at `after/journal.txt`; remove `SystemCallErrorNumber=` to get a SIGSYS with the call number |
| `R1` still weak | `wpa=3` kept: bit 0 is WPA, bit 1 is RSN |
| `R2` still weak with `rsn_pairwise=CCMP` | `wpa=3` with `wpa_pairwise=TKIP CCMP`: the group cipher stays TKIP for everybody |
| `R4` still weak | `ieee80211w=1` is optional: a station may still connect without PMF |

## Answers

- **Priorities.** In range without a password: R1 to R5 (offline guessing of the PSK, forged management frames, WPS PIN)
  and C1. With the password: C3, C2. After code execution in the daemon: D1 to D4. C5 needs a local account.
- **Reading a root-only file.** systemd reads it as root and gives the service a private copy (`LoadCredential=`). The
  daemon sees it in `$CREDENTIALS_DIRECTORY`.
- **Why is the beacon the reference for R1 to R5?** A setting can be overridden, misspelled, or unsupported by the driver.
  The station only knows the beacon.
- **Why keep `CAP_NET_ADMIN`, which is powerful?** nl80211 requires it. The remaining risk is network configuration; the
  address family, system call, and file system limits contain the rest. A network namespace that holds only the radio goes further.
- **Does a WPA3-only network stop a dictionary attack?** Offline, yes: each guess needs an exchange with the AP. Online
  guessing and a password shared by all stations remain.

## Details worth knowing

- `systemd-box.sh` exists because the init of the VM is not systemd. It makes its mounts shared: without this, systemd
  cannot hand the credential to the unit.
- The WPS control reads `wps_state` too, because this hostapd cannot announce WPS.
