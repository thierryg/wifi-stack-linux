# L07 trainer notes

**Timing.** 10 minutes to read `trace.txt` and `wpas.log` (about 7 seconds of the recording are the scan), 20 for the rules, 10 to present the timelines. Let two groups compare their annotations.

## Usual failures

- **Negative or huge times.** The offset is missing, or was added instead of subtracted.
- **`drv_sta_state` without the transition.** The pattern must capture `state: 0->1`.
- **Rules in the wrong order.** The first matching rule wins, so a general pattern hides the specific ones that follow.
- **"Message 3" not found.** With SAE and PMF the log says `RSN: RX message 3`, while message 1 is logged as `WPA: RX message 1`.
- **Nothing in the trace.** The events belong to modules: they exist only once `mac80211` and `cfg80211` are loaded.

## Answers

- **Wrong password.** Both `rdev_auth` calls appear, then the AP rejects the confirm: no `1->2` transition and no `rdev_assoc`. wpa_supplicant tries again a few times, so the pattern repeats. The daemons decide. mac80211 only transports the SAE bytes.
- **Cached PMK.** The two SAE exchanges are replaced by a single open-system authentication (`auth type: 0`), and the association request carries a PMKID. The 4-way handshake remains, because it creates fresh keys.
- **Who opens the port?** The daemon, with `NL80211_CMD_SET_STATION` and the AUTHORIZED flag. mac80211 never decides that a handshake is complete.
- **Why are the messages 1 to 4 so slow?** Debug kernel, and each message crosses the netlink socket in both directions.

`start/` has two rules and no clock conversion. It passes one criterion of eight (its few lines are annotated).
