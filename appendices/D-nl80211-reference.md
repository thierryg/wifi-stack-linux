# D. nl80211 reference

Source: `include/uapi/linux/nl80211.h`, Linux 7.3 (stable UAPI: numbers and semantics do not change once released). The machine-readable description is `Documentation/netlink/specs/nl80211.yaml`; it does not cover every command, so the header stays the authority.

## Commands by task

| Task | Commands |
|---|---|
| Device | `GET_WIPHY`, `SET_WIPHY`, `NEW_WIPHY`, `SET_WIPHY_NETNS` |
| Interface | `GET_INTERFACE`, `NEW_INTERFACE`, `SET_INTERFACE`, `DEL_INTERFACE` |
| Scan | `TRIGGER_SCAN`, `GET_SCAN`, `ABORT_SCAN`, `START_SCHED_SCAN` |
| Connection, SME in the daemon or kernel | `AUTHENTICATE`, `ASSOCIATE`, `DEAUTHENTICATE`, `DISASSOCIATE` |
| Connection, SME in the device | `CONNECT`, `DISCONNECT`, `EXTERNAL_AUTH`, `UPDATE_CONNECT_PARAMS` |
| Stations and keys | `GET_STATION`, `SET_STATION`, `NEW_KEY`, `SET_KEY`, `DEL_KEY` |
| Access point | `START_AP`, `SET_BEACON`, `STOP_AP`, `CHANNEL_SWITCH`, `COLOR_CHANGE_REQUEST` |
| Frames | `REGISTER_FRAME`, `FRAME`, `CONTROL_PORT_FRAME`, `REMAIN_ON_CHANNEL` |
| Regulatory and DFS | `GET_REG`, `REQ_SET_REG`, `RELOAD_REGDB`, `RADAR_DETECT` |
| Multi-link | `ADD_LINK`, `REMOVE_LINK`, `ADD_LINK_STA`, `ASSOC_MLO_RECONF`, `SET_TID_TO_LINK_MAPPING` |
| Mesh | `JOIN_MESH`, `LEAVE_MESH`, `GET_MPATH`, `SET_MESH_CONFIG` |
| Device specific | `VENDOR`, `TESTMODE` |

All names start with `NL80211_CMD_`.

## Multicast groups

| Group | Content |
|---|---|
| `config` | Device and interface changes |
| `scan` | Scan started, results ready, aborted |
| `regulatory` | Regulatory domain changes, beacon hints |
| `mlme` | Authentication, association, connect, disconnect, roam, station events |
| `vendor` | Vendor events |
| `nan` | Wi-Fi Aware events |
| `testmode` | Test mode events, when built in |

## Main attributes

| Attribute | Type | Use |
|---|---|---|
| `NL80211_ATTR_WIPHY` | u32 | Device index |
| `NL80211_ATTR_IFINDEX` | u32 | Interface with a netdev |
| `NL80211_ATTR_WDEV` | u64 | Interface without a netdev (P2P device, NAN) |
| `NL80211_ATTR_MAC` | 6 bytes | Station, BSS, or MLD address |
| `NL80211_ATTR_SSID` | up to 32 bytes | Not a string: may contain any byte |
| `NL80211_ATTR_WIPHY_FREQ` | u32, MHz | Control channel |
| `NL80211_ATTR_BSS` | nested | One scan result |
| `NL80211_ATTR_STA_INFO` | nested | Station counters |
| `NL80211_ATTR_MLO_LINKS` | nested array | One entry per link |
| `NL80211_ATTR_MLO_LINK_ID` | u8 | Link that a request or event concerns |
| `NL80211_ATTR_SPLIT_WIPHY_DUMP` | flag | Ask for the complete, split device description |
| `NL80211_ATTR_SOCKET_OWNER` | flag | Undo the operation when the socket closes |
| `NL80211_ATTR_EXT_FEATURES` | bitmap | Optional features |

## Rules for a robust client

1. Resolve the family identifier at run time with `CTRL_CMD_GETFAMILY`.
2. Set `NL80211_ATTR_SPLIT_WIPHY_DUMP` when dumping devices, and merge messages that carry the same device index.
3. Ignore unknown attributes. Do not assume that an optional one is present.
4. Subscribe to the multicast group *before* sending the request whose event you expect.
5. Enable extended ACKs (`NETLINK_EXT_ACK`) and log the message: it often names the attribute at fault.
6. Handle `NLM_F_DUMP_INTR`: the list changed during the dump, so start again.
7. Handle `ENOBUFS`: events were lost, so read the state again.
