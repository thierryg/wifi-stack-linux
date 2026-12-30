# L17. Control the daemons by program

**Goal.** Drive wpa_supplicant through its control socket from a small Python program, and make it react to the real events of a connection: a roam that an access point forces, a disconnection with no deauthentication, and the reconnection that follows.

**Duration.** 30 minutes. **Module.** 18.

## Needs

- Docker and the `wifi-course/lab:7.3` image
- Three `mac80211_hwsim` radios, two for the access points and one for the station
- `hostapd`, `wpa_supplicant`, `python3`, and `jq` from the lab image
- `src/common/wpa_ctrl.h` of hostap 2.12 for the event names

::: security
Each control socket is a security boundary: a program that can send commands to wpa_supplicant can change the network the station joins. `start/wifi-watch.py` binds its own socket under a private temporary directory and talks only to the named interface. Keep the control directory (`/run/wpa_supplicant`) restricted on a real product, and never expose the socket to another namespace or user.
:::

## Steps

Work in `start/`, then run your version in the VM as often as you like:

```sh
labs/common/lab-run.sh L17 start        # your version, then the check
labs/common/lab-run.sh L17              # the reference solution
labs/common/lab-run.sh L17 shell        # a shell in the VM, to explore
```

Results land in `build/labs/L17/`: `run.log` is the output of your script, `check.log` the verdict.

The testbed builds two access points on one bridge (`lab-roam`, SAE, PMF), `wlan0` on channel 1 and `wlan1` on channel 6, and connects the station `wlan2`. The scenario runs itself: the station starts on `wlan0`, the first AP steers it to `wlan1` with an 802.11v BSS Transition request, then `wlan1` goes down with no deauthentication frame, so the station falls back to `wlan0`. Your job is to complete `start/wifi-watch.py`, which watches the control socket and writes one JSON object per event to `$OUT/events.jsonl`.

The program already opens two sockets (one attached for events, one for commands), reads the initial `STATUS`, and dispatches `CTRL-EVENT-CONNECTED` and `CTRL-EVENT-DISCONNECTED`. Two TODO items are left, in the `Watcher` class:

1. **TODO 1, `connected(self, bssid)`.** A `CTRL-EVENT-CONNECTED` can mean two things. If the station already had a BSSID and the new one differs, it is a **roam**: record `{"event": "roam", "old": <old BSSID>, "bssid": <new BSSID>, "signal": <dBm>, "gateway": <bool>}`, using `self.signal_dbm()` and `self.gateway_answers()`. If there was no previous BSSID, it is a fresh **connection** after an outage: record `{"event": "connected", "bssid": <bssid>, "outage": <seconds since lost>, "gateway": <bool>}`, where the outage comes from `self.lost_at`. In both cases clear `self.lost_at` and update `self.bssid`. A connected event with the same BSSID (a rekey) needs no record.
2. **TODO 2, `disconnected(self, bssid, reason, local)`.** On the first disconnection from the current AP, set `self.bssid = None`, remember `self.lost_at = time.monotonic()`, then ask the daemon to scan only the frequencies it already knows instead of every channel: build the command `"SCAN freq=" + self.options.freqs`, send it with `self.control.request(...)`, and record `{"event": "disconnect", "bssid": <bssid>, "reason": <int>, "local": <bool>, "action": <the command>, "reply": <the daemon's reply>}`. Ignore a repeated disconnection once `self.bssid` is already `None`.

Keep to the standard library; `record()` and the helpers are already written. The scenario writes `$OUT/bssids.txt` (`ap0=`, `ap1=`) for the check, which reads your JSONL with `jq`.

The check confirms, over `events.jsonl`: it is one JSON object per line; a `roam` with `old` = ap0 and `bssid` = ap1; `gateway: true` on that roam; a `disconnect` from ap1 with a numeric `reason`; that same disconnect carries `action` starting `SCAN freq=` and `reply: "OK"`; and a final `connected` back to ap0 with `outage > 0` and `gateway: true`.

## Expected result

`$OUT/events.jsonl` from the reference solution (BSSIDs abbreviated):

```json
{"time": 0.0, "event": "start", "bssid": "02:00:00:00:00:00"}
{"time": 4.2, "event": "roam", "old": "02:00:00:00:00:00", "bssid": "02:00:00:00:01:00", "signal": -30, "gateway": true}
{"time": 9.7, "event": "disconnect", "bssid": "02:00:00:00:01:00", "reason": 4, "local": false, "action": "SCAN freq=2412,2437", "reply": "OK"}
{"time": 13.1, "event": "connected", "bssid": "02:00:00:00:00:00", "outage": 3.4, "gateway": true}
```

The roam moves from ap0 to ap1 with a gateway that still answers; the disconnection is remote (`local: false`) with a reason code, and the targeted scan is accepted (`reply: "OK"`); the reconnection reports a measurable outage and a working gateway again. The `start/` script passes one of six criteria (the log has more than one line); the reference passes all six. The answers are in `trainer.md`.

## Cleanup

Nothing to undo: the virtual machine disappears with its radios and namespaces. Delete `build/labs/L17` if you want.

## Going further

- Handle `CTRL-EVENT-SSID-TEMP-DISABLED` (with `WRONG_KEY`) and stop scanning after repeated failures, the way a product would back off.
- Add `CTRL-EVENT-SIGNAL-CHANGE` and record the RSSI trend, so the roam decision can be anticipated rather than observed.
- Replace the targeted `SCAN freq=` with a full scan and compare the outage. The point of the known-frequency scan is a shorter gap.
- Run two watchers on two interfaces from one event loop, selecting on both sockets, as a connection manager would.

::: older
The control protocol has no version number and its commands have been stable for years, so this program works against older wpa_supplicant builds. Two cautions: a daemon started in a systemd unit with `PrivateTmp=yes` cannot see a client socket under `/tmp`, so bind under `/run` (the lab already uses a private temporary directory); and the exact set of events depends on the hostap build, not the kernel. Confirm the event strings with `wpa_cli` on your target.
:::
