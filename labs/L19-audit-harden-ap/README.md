# L19. Audit and harden an access point

| | |
|---|---|
| Module | 20, Attack surface and hardening |
| Duration | 40 minutes |
| Needs | Lab VM: three `mac80211_hwsim` radios, hostapd 2.12, systemd 257 |
| Result | A before-and-after report, and hostapd running in a sandbox |

## Goal

The ACME gateway ships an access point that is "compatible with everything". You audit it from three sides (the air,
the configuration, the process), harden it, and prove with experiments that the changes have an effect.

## Files

| File | Role |
|---|---|
| `vendor/` | The configuration and the unit as delivered. Do not edit |
| `start/hostapd.conf`, `start/hostapd.service` | Your work; copies of the vendor files |
| `ap-audit.sh` | 14 controls, one line each. Read-only |
| `compare.sh` | Before-and-after table; its exit status is the number of weak controls |
| `bench.sh` | Runs both sides and the experiments |
| `systemd-box.sh` | A private systemd in the VM, so that the sandbox is executed and not only read |

## Steps

### 1. Audit the vendor access point

    labs/common/lab-run.sh L19 start
    column -t -s "$(printf '\t')" build/labs/L19/before/audit.tsv

For each `WEAK` line, write down who can exploit it: anyone in radio range, a station that knows the password, or an
attacker who already runs code in the daemon. This order is your priority list.

### 2. Harden the radio side (R1 to R5)

Edit `start/hostapd.conf`. Look at `before/scan.txt` first: the station chooses among what the beacon offers, so an old
method that is still offered is a downgrade path. Keep the SSID.

`before/wps-refused.txt` shows another lesson. The hostapd of the lab image is built without `CONFIG_WPS`, and rejects
the vendor file:

```
Line 19: unknown configuration item 'wps_state'
```

The code that is not in the binary needs no setting. The bench removes these lines to run the vendor side.

### 3. Harden the configuration (C1 to C5)

Hash-to-element, beacon protection, station isolation, a secret that resists guessing, and a private file.

### 4. Sandbox the daemon (D1 to D4)

Edit `start/hostapd.service`. Iterate without the VM, since this reads the file only:

    docker run --rm -v "$PWD/labs:/labs:ro" wifi-course/lab:7.3 \
        systemd-analyze security --offline=true /labs/L19-audit-harden-ap/start/hostapd.service

A low score is not the goal: the daemon must still start. hostapd needs `CAP_NET_ADMIN` (nl80211), `CAP_NET_RAW` (packet
sockets), a runtime directory for its control socket, and its configuration. How does a daemon that is not root read a file
that only root may read?

### 5. Prove it

`bench.sh` runs three experiments on each side: a modern station, a WPA/TKIP station, and an unprotected
deauthentication frame. The frame comes from hostapd's own test command (`CONFIG_TESTING_OPTIONS`, lab builds only). The
station cannot tell it from a frame whose sender address is forged.

    labs/common/lab-run.sh L19 start        # your files
    labs/common/lab-run.sh L19              # the reference solution

## Expected result

`build/labs/L19/report.md`, from the reference solution:

@REPORT@

The experiments:

```
@BEHAVIOR@
```

The hardened station did receive the frame (`after/events.txt`), and dropped it:

```
@EVENTS@
```

The check:

```
@CHECK@
```

## Read the result with care

- D1 is a score of the *unit file*. D2 to D4 come from `/proc/PID/status` of the running daemon: they show what the kernel
  enforces.
- The old station now has no access. That is a product decision, not a side effect: a separate SSID on an isolated VLAN
  is the usual answer for devices that cannot be replaced.
- PMF does not stop jamming, nor a flood of authentication frames. It removes the cheap attack only.

## Cleanup

Nothing to clean: the VM is discarded, and the result stays in `build/labs/L19/`.

## Going further

- Add `IPAddressAllow=` for a RADIUS server, and move to WPA3-Enterprise (Lab L18).
- Compare the system calls that hostapd makes (`strace -f -c`) with `systemd-analyze syscall-filter @system-service`, and
  write a shorter list.
- Run `examples/config/wifi-harden-audit.sh` for the host side: sysctls, modules, and the regulatory domain.
- Turn `compare.sh` into a CI job that fails when a control becomes weak (Lab L23).
