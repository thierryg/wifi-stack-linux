# F. Reason and status codes

Values and names come from `enum ieee80211_reasoncode` and `enum ieee80211_statuscode` in `include/linux/ieee80211.h`, Linux 7.3. Prefixes `WLAN_REASON_` and `WLAN_STATUS_` are omitted. The *usual cause* and *first check* columns are field experience, not part of the standard: an implementation can send any code.

## Reason codes: why a connection ended

| Code | Name | Usual cause | First check |
|---|---|---|---|
| 1 | `UNSPECIFIED` | Anything | Log of the side that sent it |
| 2 | `PREV_AUTH_NOT_VALID` | AP restarted, or a wrong PSK reported early | PSK, then AP uptime |
| 3 | `DEAUTH_LEAVING` | Normal departure of the sender | Which side sent it |
| 4 | `DISASSOC_DUE_TO_INACTIVITY` | Client asleep or out of range | `ap_max_inactivity`, power save |
| 5 | `DISASSOC_AP_BUSY` | AP limit reached | `max_num_sta` |
| 6 | `CLASS2_FRAME_FROM_NONAUTH_STA` | AP lost its state | AP restart |
| 7 | `CLASS3_FRAME_FROM_NONASSOC_STA` | Client believes it is associated | AP restart, missed deauthentication |
| 8 | `DISASSOC_STA_HAS_LEFT` | Roaming | Next association in the log |
| 9 | `STA_REQ_ASSOC_WITHOUT_AUTH` | Lost authentication frame, or SAE not finished | Capture |
| 13 | `INVALID_IE` | Malformed element | Capture, versions |
| 14 | `MIC_FAILURE` | TKIP countermeasures | Remove TKIP |
| 15 | `4WAY_HANDSHAKE_TIMEOUT` | Wrong PSK, or lost EAPOL frames | PSK first, then signal |
| 16 | `GROUP_KEY_HANDSHAKE_TIMEOUT` | Client asleep during a group rekey | `wpa_group_rekey`, power save |
| 17 | `IE_DIFFERENT` | RSN element differs between beacon and handshake | Downgrade attempt, AP bug |
| 18 | `INVALID_GROUP_CIPHER` | No common group cipher | Cipher settings |
| 19 | `INVALID_PAIRWISE_CIPHER` | No common pairwise cipher | Cipher settings |
| 20 | `INVALID_AKMP` | No common AKM | WPA2 and WPA3 settings |
| 23 | `IEEE8021X_FAILED` | EAP failure | RADIUS log, certificates, clock |
| 34 | `DISASSOC_LOW_ACK` | Too many lost frames | Signal, interference, `disassoc_low_ack` |

Two questions come before the number. *Who sent it?* `iw event` and the kernel log say whether the disconnection was local. *Was it protected?* With PMF, an unprotected deauthentication is ignored, so a code that arrives in one is suspect.

```text
wlan0: deauthenticated from 02:00:00:00:00:00 (Reason: 15=4WAY_HANDSHAKE_TIMEOUT)
wlan0: deauthenticating from 02:00:00:00:00:00 by local choice (Reason: 3=DEAUTH_LEAVING)
```

The first form is a frame that was received, the second a decision of this host. Both messages are in `net/mac80211/mlme.c`.

## Status codes: why a request was refused

| Code | Name | Usual cause | First check |
|---|---|---|---|
| 0 | `SUCCESS` |  |  |
| 1 | `UNSPECIFIED_FAILURE` | Anything, including a wrong SAE password on some APs | AP log |
| 10 | `CAPS_UNSUPPORTED` | Capability mismatch | Band and PHY settings |
| 12 | `ASSOC_DENIED_UNSPEC` | Local policy: ACL, load | AP configuration |
| 13 | `NOT_SUPPORTED_AUTH_ALG` | SAE to an AP without WPA3, or the reverse | `key_mgmt` |
| 15 | `CHALLENGE_FAIL` | Wrong SAE password | Password |
| 16 | `AUTH_TIMEOUT` | Lost frames | Signal |
| 17 | `AP_UNABLE_TO_HANDLE_NEW_STA` | Station table full | `max_num_sta`, device limit |
| 18 | `ASSOC_DENIED_RATES` | No common basic rate | Basic rates |
| 30 | `ASSOC_REJECTED_TEMPORARILY` | PMF: the AP still has a session, SA Query runs | Wait for the comeback time |
| 31 | `ROBUST_MGMT_FRAME_POLICY_VIOLATION` | PMF required on one side only | `ieee80211w` |
| 37 | `REQUEST_DECLINED` | Policy refusal | AP log |
| 40 | `INVALID_IE` | Malformed or unexpected element | Capture |
| 41 | `INVALID_GROUP_CIPHER` | Cipher mismatch | `group` |
| 42 | `INVALID_PAIRWISE_CIPHER` | Cipher mismatch | `rsn_pairwise` |
| 43 | `INVALID_AKMP` | AKM mismatch | `wpa_key_mgmt` |
| 76 | `ANTI_CLOG_REQUIRED` | Normal under load: the AP wants a token | Flooding, if permanent |
| 112 | `FILS_AUTHENTICATION_FAILURE` | FILS keys or cache | Full authentication |
| 126 | `SAE_HASH_TO_ELEMENT` | Normal: SAE uses hash-to-element | Nothing |
| 127 | `SAE_PK` | Normal: SAE uses a public key | Nothing |
| 133 | `DENIED_TID_TO_LINK_MAPPING` | AP refuses the mapping | MLO settings |

A status code answers a request (authentication, association, action). A reason code explains an end. Do not mix the two tables: 15 means *challenge failure* in one and *4-way handshake timeout* in the other.
