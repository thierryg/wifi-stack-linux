# L18 trainer notes

**Timing.** 5 minutes for the certificates and the lay of the test bed, 10 for WPA3-Personal, 10 for EAP-TLS, 10 for server authentication and the two rogue attempts.

## Answers

Four files change in `start/`. The reference copies are in `solution/`.

**`sae-ap.conf`** (criteria 1, 2): WPA3-Personal only.

```ini
wpa_key_mgmt=SAE
sae_password=correct horse battery staple
sae_pwe=1
ieee80211w=2
```

Drop the `wpa_passphrase` line and the `WPA-PSK` from the AKM list: as long as the beacon offers suite 2, a forged WPA2-only access point can still collect a handshake and guess the passphrase offline (Module 19). `beacon_prot=1` and `transition_disable=0x01` are good practice and are in the reference, but the check does not require them.

**`sae-sta.conf`** (criteria 1, 2, 3): `key_mgmt=SAE`, `sae_password="..."`, `ieee80211w=2`, `sae_pwe=1`. The check reads `key_mgmt=SAE`, `pmf=2`, and `sae_h2e=1` from the station status, then a clean ping.

**`eap-ap.conf`**: no change needed. It already runs the EAP server built into hostapd, with the lab CA and the server certificate. The station connects to it as delivered, because `eap-sta.conf` offers the client certificate.

**`eap-sta.conf`** (criteria 4 to 10): add

```ini
ca_cert="/tmp/l18-pki/ca.pem"
domain_match="radius.lab.example"
```

`ca_cert` makes the station verify the chain; `domain_match` makes it verify the name. With both, the genuine server (`radius.lab.example`, signed by the lab CA) is accepted, and the two rogues are refused.

| Criterion | Where it is proven |
|---|---|
| SAE connected, AKM SAE, PMF on | `sae-sta-status.txt`: `wpa_state=COMPLETED`, `key_mgmt=SAE`, `pmf=2` |
| SAE used hash-to-element | `sae_h2e=1`, from `sae_pwe=1` on both sides |
| SAE data passes | `sae-sta-ping.txt`: `0% packet loss` |
| EAP-TLS connected, method TLS, port authorized | `eap-sta-status.txt`: `selectedMethod=13`, `suppPortStatus=Authorized` |
| EAP-TLS data passes | `eap-sta-ping.txt`: `0% packet loss` |
| Station checks CA and name | `ca_cert=` and `domain_match=` both present in the copied `eap-sta.conf` |
| Unknown CA rejected (reason 1) | `rogue-ca.log`: `CTRL-EVENT-EAP-TLS-CERT-ERROR reason=1` |
| No connection to rogue 1 | `rogue-ca.log` has no `CTRL-EVENT-CONNECTED`, status is not `COMPLETED` |
| Wrong name rejected (reason 10) | `rogue-name.log`: `CTRL-EVENT-EAP-TLS-CERT-ERROR reason=10` |
| No connection to rogue 2 | same, for `rogue-name` |

The two reason numbers are from wpa_supplicant's `tls_fail_reason`: 1 is `TLS_FAIL_UNTRUSTED` (the chain does not reach a trusted CA), 10 is `TLS_FAIL_DOMAIN_MISMATCH` (`domain_match` did not match the certificate name). Rogue 1 uses `rogue.pem`, the right name signed by `rogue-ca`, so it fails at the chain, reason 1. Rogue 2 uses `other.pem`, the wrong name signed by the trusted CA, so it passes the chain and fails on the name, reason 10.

## Usual failures

- **Only `ca_cert`, no `domain_match`.** Rogue 2 connects, because `other.pem` is signed by the same CA. Criteria 9 and 10 fail. This is the point of the lab: a CA says who may sign, not which server.
- **Only `domain_match`, no `ca_cert`.** With no CA to anchor the chain, wpa_supplicant does not verify the certificate at all, so the name check is not reached. Criterion 6 also wants both lines present.
- **SAE stays in `SCANNING`.** `sae_pwe` mismatched between the two sides. Set 1 on both, or set 2 on both. The lab uses 1.
- **`pmf` is 1, not 2.** `ieee80211w=1` is the transition value and lets a station connect without protection. SAE requires 2.
- **Passphrase under `wpa_passphrase` on the SAE access point.** With `wpa_key_mgmt=SAE` the key must be `sae_password`; `wpa_passphrase` is the WPA2 name and is ignored for SAE.
- **Edited the files in `solution/`.** The `start` run reads `start/`. Edit there, or you keep running the reference.

## Going further

- **`ca_cert` only.** Rogue 2 (`www.lab.example`) is accepted: the chain is valid, nothing checks the name. This is the single most common serious error in enterprise Wi-Fi.
- **`domain_suffix_match="lab.example"`.** It accepts any name ending in `lab.example`, so it would accept `www.lab.example` as well: too loose here. `domain_match` requires the full name and is the right tool when you control the server name.
- **`anonymous_identity`.** The real identity (`device-0001@lab.example`) should no longer appear in the access point log before the TLS tunnel is up; only the realm travels in the clear.
- **`transition_disable=0x01`.** wpa_supplicant reports `CTRL-EVENT-TRANSITION-DISABLE` and refuses WPA2 for this SSID afterward. With `update_config=0` the change is in memory only, so a profile manager must persist it.

The answers above match `solution/`. The check does not store digests; it reads the connection states and the certificate-error reasons directly from the result files. `start/` passes three of the ten criteria as delivered: the enterprise station still connects to the genuine server and passes data (criteria 4 and 5), and the personal station connects over WPA2-PSK and passes data (criterion 3, which only checks the ping). The SAE-specific criteria fail because the station uses `key_mgmt=WPA-PSK`, criterion 6 fails because the server is not authenticated, and criteria 7 to 10 fail because the station trusts any server, so both rogues connect.
