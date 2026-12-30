# L13 trainer notes

**Timing.** 10 minutes for Part A (the intersection and the three channel tables), 15 for Part B up to `AP-ENABLED` (most of it the 60 s CAC), 10 for the radar and the discussion.

## Answers

Keyed to the seven criteria in `check.sh`.

1. **Driver hints intersect to 98.** With `regtest=3` (`HWSIM_REGTEST_DIFF_COUNTRY`), two radios send driver hints for two different countries. `reg_rules_intersect()` keeps the common frequency ranges, the smaller bandwidth, the smaller EIRP, the longer CAC time, and the union of the flags. cfg80211 cannot name the result, so it reports country `98`. The TODO is one `iw reg get > "$OUT/reg-driver-hints.txt"`, after `lab_wait` for `^country 98`.
2. **The channel table differs between countries.** After reloading with plain radios, `iw reg set US|FR|JP` then `iw phy <phy> channels`. The check concatenates channel and state per country and wants at least two distinct tables; in practice all three differ. The meaningful rows:
   - Channel 12: `no-IR` in the US (passive, 2.4 GHz edge), usable in FR and JP.
   - Channel 14: `absent` in the US and FR, present in JP (11b/DSSS only, `no-IR`).
   - Channel 52: `enabled,radar` everywhere (DFS at 5 GHz).
   - Channel 149: `enabled` in the US (5.8 GHz band), `absent` in FR and JP.
   The awk in the solution tags each channel `enabled`/`disabled`, then appends `,no-IR` on `No IR` and `,radar` on `Radar detection`, or `absent` when the channel is not listed.
3. **AP on a radar channel, after the CAC.** Channel 52 is 5260 MHz. `ieee80211h=1` turns on DFS. hostapd starts a CAC through `NL80211_CMD_RADAR_DETECT`, listens for 60 s (`DFS CAC time: 60000 ms`), logs `DFS-CAC-COMPLETED success=1 freq=5260`, then `AP-ENABLED`. The check wants both `channel 52 (5260 MHz)` in `ap-before.txt` and the `DFS-CAC-COMPLETED` line.
4. **hostapd received the radar event.** Writing `1` to `dfs_simulate_radar` in the phy's hwsim debugfs makes the driver report a detection. cfg80211 calls `cfg80211_radar_event()`, hostapd logs `DFS-RADAR-DETECTED freq=5260`.
5. **The AP left the channel.** hostapd picks a new channel (`hostapd_dfs_radar_detected()` → `DFS-NEW-CHANNEL`), announces a channel switch (CSA), and mac80211 leaves channel 52 within the ten-second budget. `ap-after.txt` shows a non-52 channel; the check requires a `channel N` line and the absence of `channel 52 `.
6. **The station followed without a new association.** The CSA is in the beacon; the station obeys it and changes frequency without authenticating again. `sta-after.txt` shows the AP's new frequency, and `wpas.log` holds exactly one `CTRL-EVENT-CONNECTED` (from the original association in B2).
7. **Channel 52 is unavailable.** A detection sets the channel to `unavailable` for the non-occupancy period, `IEEE80211_DFS_MIN_NOP_TIME_MS` = 30 minutes. `channel52-after.txt` reads `DFS state: unavailable`.

The answers in `check.sh` are not digests here: the criteria are structural (grep and awk on the recorded files), so reading `check.sh` does not spoil the lab. `start/` passes zero of seven criteria until the four TODO items are done: Part A writes nothing, and the AP sits on channel 36.

## Usual failures

- **No `country 98`.** The learner read `iw reg get` too early, before the second driver hint was processed. Hints are queued and judged one at a time; poll with `lab_wait` for `^country 98` first.
- **One channel table, not three.** `iw reg set` was issued but the domain had not changed yet when `iw phy channels` ran. Wait for the global domain to show the new country between the set and the read.
- **CAC never completes.** Channel left at 36 (not a DFS channel, so no CAC and no DFS to demonstrate), or the wait is shorter than 60 s. `lab_wait 80` covers the full CAC.
- **AP does not leave.** `ieee80211h=1` missing, or the radar written to the wrong phy. Find the AP's phy with `iw dev wlan0 info`, not the station's.
- **Two `CTRL-EVENT-CONNECTED`.** The station was torn down and reconnected instead of following the CSA. That happens if the AP's new channel is one the station's scan list does not include; keep the move within the band and let the beacon carry the switch.
- **Empty `channel52-after.txt`.** `grep -F '[52]'` also matches `[152]` on some tables; the reference anchors on the exact block. Check that the file holds the 5260 MHz entry.

## Going further

- **Non-occupancy expiry.** After 30 minutes `cfg80211_dfs_channels_update_work()` moves the channel from `unavailable` back to `usable`, not `available`: a fresh CAC is required before the AP may beacon there again. In the ETSI region a *completed* CAC can stay valid (pre-CAC), which is a separate mechanism.
- **Background radar.** `enable_background_radar=1` with a driver that implements `set_radar_background` (`mt7915`, `mt7996`, `mac80211_hwsim` in 7.3) runs the next channel's CAC on a spare chain, so the switch after a detection has no 60 s gap. Look for `DFS-CAC-START` on the standby channel.
- **Rogue country element.** A country element in a beacon is unauthenticated. Without `REGULATORY_STRICT_REG` or a self-managed driver, the announced country replaces the user's setting for the duration of the association; `regulatory_hint_disconnect()` restores it on disconnection.
- **One hint vs. two.** `regtest=1` sends a single driver hint, which *replaces* the core domain (`__reg_process_hint_driver()`); no intersection, no `98`.
