# G. Tracepoints and debugfs

Everything here is **debug only**: names, formats, and presence can change in any release. Read in Linux 7.3 (`net/wireless/trace.h`, `net/mac80211/trace.h`, `net/mac80211/debugfs*.c`). Do not build product features on it.

## Tracepoint systems

| System | Shows | Naming |
|---|---|---|
| `cfg80211` | Requests to the driver and events from it | `rdev_*` for requests, `cfg80211_*` for notifications |
| `mac80211` | Calls to the driver and its calls back | `drv_*` for callbacks, `api_*` for driver to mac80211 |
| `mac80211_msg` | mac80211's messages, with `CONFIG_MAC80211_MESSAGE_TRACING` | `mac80211_info`, `mac80211_dbg`, `mac80211_err` |
| Driver | Firmware commands, descriptors | for example `iwlwifi`, `ath11k`, `ath12k` |

`cfg80211` and `mac80211` list more than 350 events together. Return values have their own events: `rdev_return_int`, `drv_return_int`, `api_return_void`.

## Events to record first

| Question | Events |
|---|---|
| Did the request reach the kernel? | `cfg80211:rdev_scan`, `rdev_auth`, `rdev_assoc`, `rdev_connect` |
| Did the driver accept it? | `cfg80211:rdev_return_int`, `mac80211:drv_return_int` |
| How far did the station get? | `mac80211:drv_sta_state` |
| Which key was installed, and when? | `cfg80211:rdev_add_key`, `mac80211:drv_set_key` |
| Who ended the connection? | `mac80211:api_connection_loss`, `api_beacon_loss`, `cfg80211:rdev_deauth` |
| Did the firmware restart? | `mac80211:api_restart_hw`, `drv_reconfig_complete` |
| Is a queue stopped? | `mac80211:stop_queue`, `wake_queue` |
| Where was the packet dropped? | `skb:kfree_skb`, with its drop reason |

```sh
trace-cmd record -e cfg80211 -e mac80211 -- sleep 10
trace-cmd report | less
```

High-rate events such as `drv_wake_tx_queue` flood the buffer under traffic: exclude them when you study the control plane.

## debugfs of mac80211

Root: `/sys/kernel/debug/ieee80211/phy0/`, with `CONFIG_MAC80211_DEBUGFS`.

| Path | Content |
|---|---|
| `hwflags` | Capability flags set by the driver |
| `queues` | Stop reasons per hardware queue: nonzero means stopped |
| `aqm` | Fair queuing and CoDel parameters and totals |
| `airtime_flags`, `aql_enable`, `aql_txq_limit`, `aql_pending` | Airtime fairness and queue limits |
| `reset` | Write to force a hardware restart (needs driver support) |
| `statistics/` | Counters, more with `CONFIG_MAC80211_DEBUG_COUNTERS` |
| `keys/<n>/` | Cipher, packet numbers, replays, `flags` |
| `netdev:wlan0/` | Interface state, per link in `link-<id>/` for an MLD |
| `netdev:wlan0/active_links` | Links in use; writable on some drivers |
| `netdev:wlan0/stations/<addr>/` | `flags`, `aqm`, `airtime`, `aql`, `agg_status`, capabilities |

::: security
The `keys/<n>/key` file contains key material. Never ship debugfs mounted in a product, and never paste a full debugfs dump into a bug report.
:::
