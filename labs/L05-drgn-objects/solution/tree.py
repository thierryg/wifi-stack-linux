"""tree.py - from wiphy to stations, read from the live kernel with drgn.

Run it with drgn.sh. No lock is taken: a list may change while we walk it.
SPDX-License-Identifier: BSD-3-Clause
"""
from drgn import cast
from drgn.helpers.common.format import decode_enum_type_flags
from drgn.helpers.linux.list import list_for_each_entry

CIPHERS = {0x000FAC02: "TKIP", 0x000FAC04: "CCMP", 0x000FAC08: "GCMP",
           0x000FAC09: "GCMP-256", 0x000FAC0A: "CCMP-256"}


def mac(addr):
    return ":".join(f"{int(b):02x}" for b in addr)


def enum(value, prefix):
    return value.format_(type_name=False).strip("()").removeprefix(prefix)


# 1. cfg80211: every registered wiphy sits in a cfg80211_registered_device
for rdev in list_for_each_entry("struct cfg80211_registered_device",
                                prog["cfg80211_rdev_list"].address_of_(), "list"):
    wiphy = rdev.wiphy
    soft = wiphy.privid == prog["mac80211_wiphy_privid"]
    print(f"phy{int(rdev.wiphy_idx)} struct wiphy {hex(wiphy.address_of_())}"
          f" mlme={'mac80211' if soft else 'firmware'}")
    if not soft:
        continue
    # 2. mac80211: ieee80211_local is the private area behind the wiphy
    local = cast("struct ieee80211_local *", wiphy.priv)
    print(f"  ieee80211_local {hex(local)}"
          f" driver_ops={prog.symbol(local.ops).name}")

    # 3. interfaces: public vif and wdev are embedded in ieee80211_sub_if_data
    for sdata in list_for_each_entry("struct ieee80211_sub_if_data",
                                     local.interfaces.address_of_(), "list"):
        print(f"  {sdata.name.string_().decode()} ieee80211_sub_if_data {hex(sdata)}"
              f" type={enum(sdata.vif.type, 'NL80211_IFTYPE_')}"
              f" addr={mac(sdata.vif.addr)}")

        # 4. stations: one list per device, so keep those of this interface
        for sta in list_for_each_entry("struct sta_info",
                                       local.sta_list.address_of_(), "list"):
            if sta.sdata != sdata:
                continue
            key = sta.ptk[sta.ptk_idx]
            cipher = CIPHERS.get(int(key.conf.cipher), "?") if key else "none"
            flags = decode_enum_type_flags(sta._flags, prog.type("enum ieee80211_sta_info_flags"))
            print(f"    sta {mac(sta.addr)} sta_info {hex(sta)}"
                  f" state={enum(sta.sta_state, 'IEEE80211_STA_')} ptk={cipher}"
                  f" fast_tx={'yes' if sta.fast_tx else 'no'}")
            print(f"      flags {flags.replace('WLAN_STA_', '')}")
