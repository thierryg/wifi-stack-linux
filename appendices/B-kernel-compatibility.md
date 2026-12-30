# B. Kernel compatibility matrix

The table gives the first release (`.0`) that contains the item. It was built by searching the release tags of the kernel, from 6.1 to 7.4, in `include/net/cfg80211.h`, `include/net/mac80211.h`, `include/uapi/linux/nl80211.h`, `net/mac80211/ieee80211_i.h`, and `net/mac80211/main.c`. "6.1 or earlier" means that the search did not go further back. A symbol can exist before any driver uses it, so check your driver as well.

## Multi-link operation

| Item | First release | Where |
|---|---|---|
| `struct ieee80211_link_sta`, `link_conf[]`, `active_links` | 6.1 or earlier | `mac80211.h` |
| `.change_vif_links`, `.change_sta_links` | 6.1 or earlier | `mac80211.h` |
| `NL80211_ATTR_MLO_LINKS` | 6.1 or earlier | `nl80211.h` |
| `dormant_links` | 6.5 | `mac80211.h` |
| `.can_activate_links` | 6.8 | `mac80211.h` |
| `NL80211_CMD_SET_TID_TO_LINK_MAPPING` | 6.8 | `nl80211.h` |
| `.can_neg_ttlm` | 6.9 | `mac80211.h` |
| `NL80211_CMD_ASSOC_MLO_RECONF`, EPCS | 6.14 | `nl80211.h` |

6.1 has the structures, but not a usable feature. For MLO in a product, start from a recent stable kernel and the driver matrix of Appendix J.

## Locking and work

| Item | Release | Consequence |
|---|---|---|
| `wiphy_lock()` | 6.1 or earlier | One mutex per device |
| `wiphy_work`, `wiphy_delayed_work` | first in 6.5 | Work that runs with the wiphy mutex held |
| `sta_mtx`, `key_mtx`, `chanctx_mtx`, `mtx` in `ieee80211_local` | last in 6.6 | From 6.7, the wiphy mutex protects this state |
| `wiphy_hrtimer_work` | first in 6.18 | Precise timers under the wiphy mutex |

`iflist_mtx` still exists in 7.4. A driver backported across the 6.6 to 6.7 boundary needs its locking reviewed, not only recompiled.

## Data path and channels

| Item | First release | Consequence |
|---|---|---|
| `.wake_tx_queue` mandatory | 6.2 | `ieee80211_alloc_hw_nm()` rejects a driver without it |
| `ieee80211_handle_wake_tx_queue()` | 6.2 | Default for simple drivers |
| `punctured` in cfg80211 | 6.3 | Before that, no puncturing in the API |
| `struct wiphy_radio`, `n_radio` | 6.11 | One wiphy, several radios |
| `NL80211_ATTR_WIPHY_RADIOS` | 6.11 | User space sees these radios |

## Next generation

| Item | First release |
|---|---|
| S1G primary channel handling (`s1g_primary`) | 6.18 |
| UHR capabilities in nl80211, cfg80211, and mac80211 | 7.0 |
| Incumbent signal command in nl80211 | 7.1 |

## How to check for yourself

```sh
# In a kernel git tree: first release tag that contains the commit adding a symbol
git log -S'can_neg_ttlm' --reverse --oneline -- include/net/mac80211.h | head -1
git describe --contains <commit>
```

## Which kernel to choose

On December 29, 2026, kernel.org listed 7.4 as mainline, 7.3 as stable, and 6.18, 6.12, 6.6, and 6.1 as long-term releases. 7.3 was **not** listed as a long-term release. For a product that starts today, 6.18 is the safe base, unless a driver or an MLO feature needs more. Check <https://www.kernel.org/category/releases.html> for the end dates.
