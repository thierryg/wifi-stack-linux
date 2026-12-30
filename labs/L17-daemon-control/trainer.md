# L17 trainer notes

**Timing.** 10 minutes to read the skeleton and the control protocol, 10 to write the two TODO items, 10 to run the scenario and discuss the outage and the targeted scan.

## Answers

Keyed to the six criteria in `check.sh` (all evaluated with `jq` over `events.jsonl`).

1. **One JSON object per line.** `record()` already does this (`json.dumps` per line, `flush=True`). The check wants more than one line, which any run with a `start` plus one real event satisfies.
2. **Roam, with old and new BSSID.** In `connected()`, compare the new BSSID to `self.bssid`. When both are set and differ, it is a roam:
   ```python
   previous, self.bssid = self.bssid, bssid
   if previous and previous != bssid:
       self.record("roam", old=previous, bssid=bssid,
                   signal=self.signal_dbm(), gateway=self.gateway_answers())
   ```
   The check wants `old == ap0` and `bssid == ap1`, which is the 802.11v steer from channel 1 to channel 6.
3. **Gateway checked after the roam.** `self.gateway_answers()` pings the gateway through the interface; the bridge connects both APs so it answers. The check wants `gateway == true` on the roam.
4. **Disconnection with a reason code.** In `disconnected()`, guard against the repeated event, then record the reason as an integer:
   ```python
   if self.bssid is None:
       return
   self.bssid, self.lost_at = None, time.monotonic()
   ```
   The check wants a `disconnect` from ap1 with `reason` of type number. The reason is typically 4 (inactivity) or similar; the AP went down with no deauthentication, so `local` is false.
5. **Targeted scan accepted.** Still in `disconnected()`:
   ```python
   command = "SCAN freq=" + self.options.freqs
   self.record("disconnect", bssid=bssid, reason=reason, local=local,
               action=command, reply=self.control.request(command))
   ```
   `--freqs` defaults to `2412,2437` (the two AP channels). The check wants `action` to start with `SCAN freq=` and `reply == "OK"`.
6. **Reconnection with outage and gateway.** Back in `connected()`, the branch where there was no previous BSSID:
   ```python
   elif not previous:
       outage = None if self.lost_at is None else round(time.monotonic() - self.lost_at, 3)
       self.record("connected", bssid=bssid, outage=outage, gateway=self.gateway_answers())
   self.lost_at = None
   ```
   The check wants `connected` back to ap0 with `outage > 0` and `gateway == true`. The outage is the real gap between losing ap1 and associating with ap0.

Note that `start/run.sh` simply re-runs `solution/run.sh` with `L17_SCRIPT=start/wifi-watch.py`, so the only difference between a start run and the reference is which Python file is used. The unfinished `start/wifi-watch.py` emits `raw-connected` and `raw-disconnected` instead of the real events, so it passes criterion 1 only (the log has more than one line) and fails the other five.

## Why two sockets

The program opens two control connections: one `ATTACH`ed to receive unsolicited events, one for commands and their replies. Mixing them means an event can arrive while you wait for a command's reply, and you then have to sort the two. Each `Control` binds its own address under a private temporary directory, because wpa_supplicant replies with a datagram to the sender's path; forgetting the `bind()` is the classic mistake (commands sent, no reply ever read).

## Usual failures

- **No reply to any command.** The client socket was not bound to a name of its own, or a `PrivateTmp=` daemon cannot reach the client's `/tmp` socket. The skeleton already binds under `tempfile.mkdtemp`, so this bites only if the learner rewrites `Control`.
- **Roam recorded as a connection (or vice versa).** `self.bssid` not updated, or the old value read after it was overwritten. Capture `previous` before reassigning.
- **`outage` is null.** `self.lost_at` not set in `disconnected()`, or cleared too early. Set it on the disconnection, read it on the next connection, then clear it.
- **Double disconnect.** wpa_supplicant can emit the event more than once; without the `if self.bssid is None: return` guard the second one overwrites the state and the later `connected` is misread as a roam.
- **`reply` is not `OK`.** The frequencies are wrong for the band, or a scan is already running. The defaults (`2412,2437`) match the two AP channels; a busy scan returns `FAIL-BUSY`.
- **Rekey logged as a reconnection.** A `CTRL-EVENT-CONNECTED` with the same BSSID must produce no record; only clear `self.lost_at`.

## Going further

- **Back off on repeated failures.** `CTRL-EVENT-SSID-TEMP-DISABLED` carries a reason such as `WRONG_KEY`; stop the scan-and-retry loop after a few, as a connection manager does.
- **Anticipate the roam.** `CTRL-EVENT-SIGNAL-CHANGE` plus `SIGNAL_POLL` lets the program watch the RSSI trend and prepare before the link drops.
- **Measure the scan cost.** Swap `SCAN freq=` for a full `SCAN` and compare the `outage` field; the targeted scan is the whole point of shortening the gap.
- **Two interfaces, one loop.** Select on both event sockets and manage two stations from one process, the structure a real supervisor uses.
