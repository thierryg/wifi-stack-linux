"""tree.py - from wiphy to stations, read from the live kernel with drgn.

Run it with drgn.sh. No lock is taken: a list may change while we walk it.
SPDX-License-Identifier: BSD-3-Clause
"""
from drgn import cast  # noqa: F401  (TODO 1 needs it)
from drgn.helpers.linux.list import list_for_each_entry

# 1. cfg80211: every registered wiphy sits in a cfg80211_registered_device
for rdev in list_for_each_entry("struct cfg80211_registered_device",
                                prog["cfg80211_rdev_list"].address_of_(), "list"):
    print(f"phy{int(rdev.wiphy_idx)} struct wiphy {hex(rdev.wiphy.address_of_())}")
    # TODO 1: ieee80211_local is the private area behind the wiphy (wiphy.priv)
    # TODO 2: walk local.interfaces (struct ieee80211_sub_if_data, member list)
    #         and print:   IFNAME ieee80211_sub_if_data ADDRESS type=... addr=...
    # TODO 3: walk local.sta_list (struct sta_info, member list), keep the
    #         stations of this interface, and print:
    #           sta MAC sta_info ADDRESS state=... ptk=CIPHER fast_tx=yes|no
