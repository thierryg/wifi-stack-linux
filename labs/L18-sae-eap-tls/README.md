# L18. Deploy WPA3-SAE and EAP-TLS

**Goal.** Bring up two networks, WPA3-Personal with SAE and WPA3-Enterprise with EAP-TLS, so that both connect, and make the station reject a server that presents an invalid certificate.

**Duration.** 35 minutes. **Module.** 19.

## Needs

- Docker and the `wifi-course/lab:7.3` image
- `hostapd` and `wpa_supplicant` 2.12.2, three `mac80211_hwsim` radios
- `openssl` (the lab builds a throw-away PKI with `make-pki.sh`)

::: security
`make-pki.sh` builds a real certification authority and real EC keys. They live in `/tmp/l18-pki`, are valid for two days, and are made fresh inside the VM on every run. Nothing leaves the virtual machine, and nothing is trusted outside it. Do not copy these keys anywhere, and do not reuse this script to issue certificates you intend to keep.
:::

## Steps

Work in `start/`, then run your version in the VM as often as you like:

```sh
labs/common/lab-run.sh L18 start        # your version, then the check
labs/common/lab-run.sh L18              # the reference solution
labs/common/lab-run.sh L18 shell        # a shell in the VM, to explore
```

Results land in `build/labs/L18/`: `run.log` is the output of your script, `check.log` the verdict. The test bed also copies your four configuration files into the result directory, so the check reads exactly what ran.

`testbed.sh` drives five phases: it makes the certificates, brings up the SAE access point and connects the station, brings up the enterprise access point and connects the station, then stands up two rogue enterprise access points. The two rogues reuse `eap-ap.conf` with another certificate; only your `eap-sta.conf` decides what the station does when it meets them. You edit four files in `start/`.

1. **WPA3-Personal, access point.** Edit `start/sae-ap.conf`. The vendor file still accepts WPA2-Personal (`wpa_key_mgmt=WPA-PSK SAE`, `ieee80211w=1`). Make it WPA3 only: `wpa_key_mgmt=SAE`, move the secret to `sae_password`, and require management frame protection with `ieee80211w=2`.
2. **Hash-to-element.** Add `sae_pwe=1` on the access point (H2E only). This computes the password element in constant steps and closes the Dragonblood timing side channel (Module 19).
3. **WPA3-Personal, station.** Edit `start/sae-sta.conf`: `key_mgmt=SAE`, `sae_password="..."`, `ieee80211w=2`, and `sae_pwe=1`. The passphrase is `correct horse battery staple`.
4. **Enterprise, station authenticates the server.** Edit `start/eap-sta.conf`. The station already offers its own certificate, so it connects to the genuine access point. The TODO is the other direction: without a check, the station trusts any server. Add two lines. `ca_cert="/tmp/l18-pki/ca.pem"` says **who may sign** the server certificate; `domain_match="radius.lab.example"` says **which server name** it must carry. Both are needed: one CA signs many servers (Module 19).
5. **Read the rogue attempts.** After a run, open `build/labs/L18/rogue-ca.log` and `rogue-name.log`. Rogue 1 presents the right name signed by a CA you do not trust; rogue 2 presents a certificate for `www.lab.example`, signed by your own CA. With step 4 in place the station rejects both and never completes.

## Expected result

The certificates, made and discarded with the VM (`build/labs/L18/pki.txt`):

```text
server  subject=O = Lab L18, CN = radius.lab.example X509v3 Subject Alternative Name: DNS:radius.lab.example  [trusted CA]
client  subject=O = Lab L18, CN = device-0001 X509v3 Subject Alternative Name: email:device-0001@lab.example  [trusted CA]
other   subject=O = Lab L18, CN = www.lab.example X509v3 Subject Alternative Name: DNS:www.lab.example  [trusted CA]
rogue   subject=O = Lab L18, CN = radius.lab.example X509v3 Subject Alternative Name: DNS:radius.lab.example  [NOT trusted]
```

SAE connects (`sae-sta-status.txt`):

```text
wpa_state=COMPLETED
key_mgmt=SAE
pmf=2
sae_h2e=1
```

EAP-TLS connects (`eap-sta-status.txt`), method 13 is EAP-TLS:

```text
wpa_state=COMPLETED
selectedMethod=13 (EAP-TLS)
suppPortStatus=Authorized
```

The rogue with an unknown CA is rejected with reason 1, untrusted (`rogue-ca.log`); the rogue with the wrong name is rejected with reason 10, domain mismatch (`rogue-name.log`):

```text
CTRL-EVENT-EAP-TLS-CERT-ERROR reason=1 depth=1 subject='/O=Lab L18/CN=Lab L18 CA' err='unable to get local issuer certificate'
CTRL-EVENT-EAP-TLS-CERT-ERROR reason=10 depth=0 subject='/O=Lab L18/CN=www.lab.example' err='Domain mismatch'
```

Neither rogue attempt reaches `COMPLETED`. Both working networks pass data (`0% packet loss` in the ping files). The reference run passes all ten criteria.

## Cleanup

Nothing to undo: the virtual machine disappears with its radios, and `/tmp/l18-pki` goes with it. Delete `build/labs/L18` if you want.

## Going further

- Drop `domain_match` and keep `ca_cert`. The wrong-name rogue now connects: a CA alone is not enough. Put it back.
- Switch the station to `domain_suffix_match="lab.example"`. Which of the two rogues does that accept, and why?
- Add `anonymous_identity` to `eap-sta.conf` and watch the outer identity in the access point log. The real identity should no longer appear in the clear before the tunnel.
- Set `transition_disable=0x01` on the SAE access point (the reference already does) and confirm the station records it; a managed profile must handle the `TRANSITION-DISABLE` event itself, or the protection is lost at reboot.

::: older
On Linux 6.1 and hostap 2.10, beacon protection and `sae_pwe=2` downgrade handling were less complete, and `domain_match` existed but `CTRL-EVENT-EAP-TLS-CERT-ERROR` carried fewer reason codes. Always read the reason your own build reports rather than assuming the number.
:::
