# E. cfg80211_ops and ieee80211_ops reference

In-kernel API, Linux 7.3. `struct ieee80211_ops` has 129 callbacks and `struct cfg80211_ops` has 134 in that version, so this appendix keeps the ones that most drivers need. Contexts were read in `net/mac80211/driver-ops.h` and `driver-ops.c`: "sleep" means that the wrapper calls `might_sleep()` and asserts the wiphy mutex; "atomic" means that the callback can run where sleeping is not allowed.

## ieee80211_ops: mandatory

`ieee80211_alloc_hw_nm()` in `net/mac80211/main.c` refuses a driver without these.

| Callback | Context | Role |
|---|---|---|
| `tx` | atomic | Hand over one frame; still used for frames outside the queues |
| `wake_tx_queue` | atomic | A queue has frames: pull them (mandatory since 6.2) |
| `start` | sleep | Power on; first interface comes up |
| `stop` | sleep | Power off; no frame may arrive afterwards |
| `config` | sleep | Device-wide settings: channel (without contexts), power, idle |
| `add_interface` | sleep | Accept or refuse an interface type |
| `remove_interface` | sleep | Forget the interface and every reference to it |
| `configure_filter` | sleep | RX filter flags; clear those you do not support |

Channel contexts are mandatory too, in one of two forms. A driver either implements `add_chanctx`, `remove_chanctx`, `change_chanctx`, `assign_vif_chanctx`, and `unassign_vif_chanctx`, or sets the first three to `ieee80211_emulate_add_chanctx`, `ieee80211_emulate_remove_chanctx`, and `ieee80211_emulate_change_chanctx` and leaves the last two empty. Mixing the forms is refused.

`vif_cfg_changed` and `link_info_changed` go together. `sta_state` excludes `sta_add` and `sta_remove`.

## ieee80211_ops: usual

| Callback | Context | Role |
|---|---|---|
| `vif_cfg_changed` | sleep | Interface-wide change: association, power save, ARP filter |
| `link_info_changed` | sleep | Per-link change: beacon, slot time, basic rates, power |
| `start_ap`, `stop_ap` | sleep | Beaconing starts or ends on a link |
| `sta_state` | sleep | Station state transition; allocate or free device resources |
| `sta_add`, `sta_remove` | sleep | Simpler alternative to `sta_state` |
| `sta_pre_rcu_remove` | sleep | Drop RCU-protected pointers to the station |
| `sta_notify` | atomic | Station sleeps or wakes (AP) |
| `link_sta_rc_update` | atomic | Bandwidth, NSS, or SMPS change |
| `set_key` | sleep | Install or remove a key; an error selects software crypto |
| `ampdu_action` | sleep | Aggregation session start, stop, operational |
| `conf_tx` | sleep | EDCA parameters of an access category |
| `hw_scan`, `cancel_hw_scan` | sleep | Scan in the device |
| `remain_on_channel` | sleep | Off-channel stay for P2P and offloaded frames |
| `flush` | sleep | Empty or drop the hardware queues |
| `set_tim` | atomic | Traffic indication changed (AP) |
| `get_survey` | sleep | Channel occupancy |
| `sta_statistics` | sleep | Counters that only the device knows |
| `suspend`, `resume`, `set_wakeup` | sleep | System sleep with WoWLAN |
| `reconfig_complete` | sleep | Restart finished |
| `mgd_prepare_tx`, `mgd_complete_tx` | sleep | Protect the time of an authentication exchange |
| `can_activate_links` | wiphy mutex | Is this set of links possible? |
| `change_vif_links`, `change_sta_links` | sleep | Links added or removed |
| `sync_rx_queues` | sleep | Fence for multi-queue RX before a state change |

## cfg80211_ops: what a FullMAC driver implements

All of them are called with the wiphy mutex held and may sleep, except where the kernel-doc says otherwise. cfg80211 checks pairs at registration (`net/wireless/core.c`): a driver with `connect` needs `disconnect`, one with `start_ap` needs `stop_ap`, one with `add_key` needs `del_key` and `set_default_key`.

| Callback | Role | The driver later reports with |
|---|---|---|
| `scan` | Start a scan | `cfg80211_inform_bss_data()`, `cfg80211_scan_done()` |
| `connect` | Connect to a network | `cfg80211_connect_result()` or `cfg80211_connect_done()` |
| `disconnect` | Leave the network | `cfg80211_disconnected()` |
| (firmware roams) | | `cfg80211_roamed()` |
| `add_virtual_intf`, `change_virtual_intf` | Create or change an interface | |
| `add_key`, `del_key`, `set_default_key` | Keys | |
| `get_station`, `dump_station` | Counters | |
| `start_ap`, `change_beacon`, `stop_ap` | Access point | `cfg80211_new_sta()`, `cfg80211_del_sta()` |
| `mgmt_tx` | Send a management frame | `cfg80211_mgmt_tx_status()`, `cfg80211_rx_mgmt()` |
| `external_auth` | Result of SAE done by user space | `cfg80211_external_auth_request()` |
| `set_pmksa`, `flush_pmksa` | Key cache | |
| `sched_scan_start` | Background scan in the device | `cfg80211_sched_scan_results()` |
| `set_power_mgmt` | Power save on or off | |
| `suspend`, `resume` | System sleep | `cfg80211_report_wowlan_wakeup()` |

## cfg80211_ops: what mac80211 implements for SoftMAC drivers

`net/mac80211/cfg.c` provides `auth`, `assoc`, `deauth`, `disassoc`, and nearly everything else in `mac80211_config_ops`. A SoftMAC driver never fills `cfg80211_ops`.
