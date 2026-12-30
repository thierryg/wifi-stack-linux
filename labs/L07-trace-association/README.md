# L07. Trace an association

**Goal.** Build one annotated timeline of a WPA3 association from three sources: wpa_supplicant, cfg80211, and mac80211.

**Duration.** 40 minutes. **Module.** 7.

## Needs

- Docker and the `wifi-course/lab:7.3` image
- Diagrams D15 (association across processes) and D16 (station states) of Module 7

## Steps

Work in `start/`, then run your version in the VM as often as you like:

```sh
labs/common/lab-run.sh L07 start        # your version, then the check
labs/common/lab-run.sh L07              # the reference solution
labs/common/lab-run.sh L07 shell        # a shell in the VM, to explore
```

Results land in `build/labs/L07/`: `run.log` is the output of your script, `check.log` the verdict.

`record.sh` does the recording. It starts an access point, then traces while `wlan1` connects:

- `trace-cmd record -C mono -e cfg80211 -e mac80211` gives `$OUT/trace.txt`, stamped with the monotonic clock
- `wpa_supplicant -dd -t` gives `$OUT/wpas.log`, stamped with the wall clock
- `$OUT/offset` holds the difference between the two clocks

`start/timeline.py` merges the two logs, and keeps the lines that match a rule: a source, a pattern, and an annotation. It knows two rules.

1. **One clock.** Subtract the offset from the daemon's time stamps. Until then the two logs are decades apart.
2. **Requests.** Add the `rdev_*` events: scan, authentication, association, keys, station change. They are the point where cfg80211 calls mac80211.
3. **Reports.** Add the `cfg80211_*` events, which go up to the daemon.
4. **Driver calls.** Add the `drv_*` events. Give `drv_sta_state` the event name `drv_sta_state OLD->NEW` (for example `drv_sta_state 0->1`), and name the states in the annotation.
5. **Handshake.** Add the `4-Way Handshake` and `EAPOL-Key` messages of the daemon's log.

Every line needs an annotation: say what the event *means*, not what it is called.

The trace events are *debug only*: their names and fields can change between releases.

## Expected result

An extract of `build/labs/L07/timeline.tsv`. The first column is in milliseconds. The `State:` lines, `drv_mgd_prepare_tx`, and `drv_assign_vif_chanctx` are left out.

```text
ms	source	event	annotation
[...]
6830.68	wpas	SME: Trying to authenticate	BSS selected, SME starts
6839.41	cfg80211	rdev_auth	NL80211_CMD_AUTHENTICATE, type 4 (4 is SAE)
6839.74	mac80211	drv_sta_state 0->1	NOTEXIST to NONE: the AP exists as a station
6853.09	cfg80211	cfg80211_rx_mlme_mgmt	authentication frame passed to the daemon
6865.48	wpas	SME: Trying to authenticate	BSS selected, SME starts
6868.45	cfg80211	rdev_auth	NL80211_CMD_AUTHENTICATE, type 4 (4 is SAE)
6869.77	mac80211	drv_sta_state 1->2	NONE to AUTH
6869.77	cfg80211	cfg80211_rx_mlme_mgmt	authentication frame passed to the daemon
6883.55	cfg80211	rdev_assoc	NL80211_CMD_ASSOCIATE
6890.01	mac80211	drv_sta_state 2->3	AUTH to ASSOC
6890.11	cfg80211	cfg80211_send_rx_assoc	association response passed to the daemon
6910.91	cfg80211	cfg80211_rx_control_port	EAPOL received, passed over nl80211
6927.38	wpas	WPA: RX message 1 of 4-Way Handshake	ANonce received
6939.70	wpas	WPA: Sending EAPOL-Key 2/4	SNonce and MIC sent: proves knowledge of the PMK
6942.50	cfg80211	rdev_tx_control_port	EAPOL sent over nl80211
6945.09	cfg80211	cfg80211_rx_control_port	EAPOL received, passed over nl80211
6954.03	wpas	RSN: RX message 3 of 4-Way Handshake	AP proved the PMK too, and sent the GTK
6956.87	wpas	WPA: Sending EAPOL-Key 4/4	last handshake frame
6957.95	cfg80211	rdev_tx_control_port	EAPOL sent over nl80211
6961.09	cfg80211	rdev_add_key	PTK from the daemon
6968.31	mac80211	drv_set_key	key offered to the driver
6969.72	cfg80211	rdev_change_station	station flags set to 0x2: 0x2 is AUTHORIZED
6969.73	mac80211	drv_sta_state 3->4	ASSOC to AUTHORIZED: the port is open
6973.51	cfg80211	rdev_add_key	GTK, IGTK or BIGTK from the daemon
6973.55	mac80211	drv_set_key	key offered to the driver
6975.26	cfg80211	rdev_add_key	GTK, IGTK or BIGTK from the daemon
6975.27	mac80211	drv_set_key	key offered to the driver
6976.87	wpas	CTRL-EVENT-CONNECTED	reported to the network manager
```

The station state changes tell the whole story. SAE takes two `rdev_auth` calls, one for the commit and one for the confirm. The AP already exists as a station in state NONE when the first one leaves. The port opens (`3->4`) only after the pairwise key is installed.

The delays are those of a debug kernel with KASAN and lockdep in a virtual machine. Only the order is meaningful.

## Cleanup

Nothing to undo: the virtual machine disappears with its radios. Delete `build/labs/L07` if you want.

## Going further

- Use a wrong password. Where does the timeline stop, and who decides to stop?
- Add the access point: keep the `phy0` events and merge a hostapd log.
- Reconnect with a cached PMK (`wpa_cli disconnect`, then `reconnect`). Which lines disappear?
