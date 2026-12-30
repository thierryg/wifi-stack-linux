---
module: 19
title: Wi-Fi security protocols
part: V
minutes: 120
slides: 28
labs: L18
kernel: 7.3
---

## What is protected, and what stays exposed?

After this module you can:

- read a security configuration and say which attacks it stops
- follow a key from the password to the hardware
- configure and audit WPA3-Personal, Enterprise, and Enhanced Open
- explain what 6 GHz and Wi-Fi 7 add

::: notes
Wi-Fi security is a stack of independent mechanisms, added over twenty years. Each one answers a precise attack, and most failures in the field come from believing that one mechanism covers what another one does. "We use WPA3" says nothing about beacons. "Management frames are protected" says nothing about association frames.

The thread of the module is therefore a question repeated on each slide: *protects what, against whom, starting when?* The last part matters most. Nearly everything begins at the end of the 4-way handshake, so the frames before it are the natural target, and Module 20 starts there.

IEEE and Wi-Fi Alliance requirements are paraphrased. The daemon behavior was checked in hostapd and wpa_supplicant 2.12.2, the kernel behavior in Linux 7.3. Command output comes from the lab image (Linux 7.3.11, hostap 2.12.2, simulated radios).
:::

## Four attackers, four different problems

| Attacker | Can do | Stopped by |
|---|---|---|
| Passive listener | record everything, decrypt later | encryption with forward secrecy |
| Active, in range | inject, replay, jam, relay between channels | integrity, replay counters, OCV |
| Rogue AP | announce your network name | mutual authentication |
| Malicious client | everything an authorized client may do | isolation, one key per user |

::: notes
Always name the attacker before you discuss a mechanism.

The *passive listener* leaves no trace and has unlimited time. *Forward secrecy* is the property to demand: a password learned next year must not decrypt traffic captured today. WPA2-Personal does not have it. WPA3-Personal does.

The *active attacker* does not need to be connected. A strong version relays frames between the client and the real access point (AP) on another channel, so both sides see a genuine peer. From there it can delay, drop, and replay chosen frames. Key reinstallation attacks need exactly this position.

The *rogue AP* exploits the fact that a network name is not an identity. Whoever knows the shared password can run a perfect copy of a personal network. Only a server certificate, or SAE with a public key, distinguishes the original.

The *malicious client* is the attacker most often forgotten. It holds valid credentials, and the group key. Guest networks, shared passwords, and compromised cameras all put it inside.

No Wi-Fi mechanism protects against jamming, and none hides the presence, timing, or size of your frames.
:::

## Coverage depends on the frame type

![I12. Protection coverage by frame type, as mechanisms are added](../illustrations/I12-protection-coverage.svg)

::: notes
Read the columns from left to right: each adds one mechanism.

In WPA2 without management frame protection, only the payload of data frames is encrypted. Protected Management Frames (PMF, IEEE 802.11w) then encrypts individually addressed *robust* management frames, and authenticates the group-addressed ones. In the kernel, `_ieee80211_is_robust_mgmt_frame()` gives the exact list: deauthentication, disassociation, and action frames, except the categories that must stay public.

Beacon protection authenticates beacons, for clients that are already connected. A client that is choosing a network still has no key to check them with.

The IEEE 802.11bi column reflects a draft: association frames can be encrypted when the authentication exchange has already produced a key. Support in Linux and hostap is recent and marked experimental.

Three lines remain in the clear whatever you do: MAC headers, frames sent before authentication, and control frames. Addresses, frame sizes, timing, and capabilities are visible to anyone. MAC address randomization limits tracking, but it does not hide a device while it is connected.

Use the figure as a checklist in an audit: for each red cell, ask what the product does if that frame is forged.
:::

## A Robust Security Network is negotiated in one element

| Suite 00-0F-AC | AKM in hostapd | Meaning |
|---|---|---|
| 2, 6 | `WPA-PSK`, `WPA-PSK-SHA256` | WPA2-Personal |
| 8 | `SAE` | WPA3-Personal |
| 24 | `SAE-EXT-KEY` | SAE with longer keys, for Wi-Fi 7 |
| 1, 5 | `WPA-EAP`, `WPA-EAP-SHA256` | 802.1X |
| 12 | `WPA-EAP-SUITE-B-192` | WPA3-Enterprise 192-bit |
| 18 | `OWE` | Enhanced Open |
| 4, 9, 25 | `FT-PSK`, `FT-SAE`, `FT-SAE-EXT-KEY` | with fast transition |

::: notes
A Robust Security Network (RSN) is described by the RSN element (RSNE), which the AP puts in beacons and the client echoes, with its choice, in the association request. It contains a group cipher, a list of pairwise ciphers, a list of Authentication and Key Management (AKM) suites, capabilities, and optionally key identifiers and a group management cipher. The AKM is the important choice: it decides how the first key is obtained and which hash functions derive the rest.

Two capability bits deserve attention: *management frame protection capable* and *required*. "Capable" alone means that an old client may connect without it.

The RSN extension element (RSNXE) came later, when the RSNE ran out of capability bits. It announces SAE hash-to-element, among others.

Neither element is protected in a beacon. The 4-way handshake repeats them under a message authentication code, and the client compares. That check is what defeats a downgrade by forged beacons, but only for the negotiated parameters, and only when the handshake uses a key the attacker does not have.

The suite numbers are those of `src/common/wpa_common.h`.
:::

## One master key, one key per use

![D44. RSN key hierarchy in the daemon, and the same keys in the kernel](../diagrams/D44-rsn-key-hierarchy.dot)

::: notes
The left side lives in the daemon, the right side in mac80211.

- *PMK*, pairwise master key: result of the authentication. Cached with its identifier (PMKID) in a security association entry.
- *PTK*, pairwise transient key: derived for one association from the PMK, two nonces, and two addresses. It is cut into the KCK (signs handshake messages), the KEK (encrypts the group keys in transit), and the TK (protects unicast frames). `struct wpa_sm` holds two of them, the current one and the one under negotiation.
- *GTK*, group temporal key: chosen by the AP, protects broadcast and multicast data.
- *IGTK*: authenticates group-addressed management frames.
- *BIGTK*: authenticates beacons.

Only the TK and the group keys go to the kernel, with `NL80211_CMD_NEW_KEY`. In mac80211, group keys share one array per link: indexes 0 to 3 for the GTK, 4 and 5 for the IGTK, 6 and 7 for the BIGTK. Writers hold the wiphy mutex, and the data path reads under RCU.

Every client knows the group keys. They prove that a frame comes from *a member*, not from the AP. Module 20 builds two attacks on this sentence.
:::

## Four messages prove the key and install it

![D46. 4-way handshake, and the moment each key reaches a kernel](../diagrams/D46-4way-handshake.mmd)

::: notes
Both sides already share the PMK. The handshake has three goals: prove possession of the PMK without revealing it, derive a fresh PTK, and deliver the group keys.

1. The AP sends its nonce. This message has no integrity protection, since no key exists yet.
2. The client picks a nonce, derives the PTK, and answers with a message integrity code (MIC). The AP now knows that the client has the PMK.
3. The AP proves the same, sends the group keys encrypted with the KEK, and repeats its RSNE and RSNXE. The client compares them with those of the beacon and disconnects on a difference.
4. The client confirms, and each side installs its keys.

The code is `WPA_PTK` in `src/ap/wpa_auth.c`, and `wpa_supplicant_process_3_of_4()` in `src/rsn_supp/wpa.c`. Two cfg80211 tracepoints show the result, here in the lab:

```text
hostapd-120        23.082222: rdev_add_key: phy0, [...] key_index: 0, [...] pairwise: true [...]
wpa_supplicant-125 23.082357: rdev_add_key: phy1, [...] key_index: 0, [...] pairwise: true [...]
wpa_supplicant-125 23.085615: rdev_change_station: phy1, [...] station flags set: 0x2, [...]
wpa_supplicant-125 23.086685: rdev_add_key: phy1, [...] key_index: 2, [...] pairwise: false [...]
```

Flag `0x2` is `NL80211_STA_FLAG_AUTHORIZED`. The station opens its port before it has the group keys (GTK index 2, then IGTK 5 and BIGTK 7), so a broadcast frame can be lost in between.
:::

## Freshness comes from nonces, counters, and one refusal

- Two nonces: a recorded handshake cannot be replayed
- Replay counter: an answer must match the last request
- Packet number (PN): each frame uses a value once per key
- Installing the same key again would reset the PN

```c
/* net/mac80211/key.c, ieee80211_key_link(), Linux 7.3 */
/*
 * Silently accept key re-installation without really installing the
 * new version of the key to avoid nonce reuse or replay issues.
 */
if (ieee80211_key_identical(sdata, old_key, key)) {
	ret = -EALREADY;
	goto out;
}
```

::: notes
CCMP and GCMP use the packet number as the nonce of the cipher. Two different frames encrypted with one key and one nonce leak the XOR of their contents. With GCMP the consequence is worse: the authentication key can be recovered and frames forged.

The key reinstallation attack (KRACK, 2017) broke this rule without breaking any cryptography. The attacker blocked message 4. The AP repeated message 3, and the client installed the same key a second time and restarted its packet number. The protocol allowed the repetition; no text said what to do with a key already in use.

The defense is present at two levels. wpa_supplicant remembers that the key is installed (`ptk.installed`, and similar checks for each group key). The kernel compares the new key with the old one and ignores an identical one. Either would be enough.

The group key handshake is a two-message version of the same exchange. It renews the GTK at the interval `wpa_group_rekey` (one day by default with CCMP), and when a station leaves if `wpa_strict_rekey=1`.
:::

## A WPA2 passphrase can be guessed without the network

- PMK = PBKDF2(passphrase, network name, 4096 iterations of HMAC-SHA1)
- One captured handshake lets an attacker test guesses **offline**
- Some APs even give a PMKID to anyone who starts an association
- No forward secrecy: a found passphrase opens old captures

::: security
Length is the only defense: use 16 random characters or more, or move to SAE.
:::

::: notes
The weakness is structural. Messages 1 and 2 contain both nonces, both addresses, and a MIC computed with a key that derives from the passphrase. An attacker can recompute the MIC for each candidate word, at the speed of graphics cards, and nobody sees it. The network name acts as a salt, so tables exist only for common names.

The PMKID variant needs no client at all. The identifier is a keyed hash of public values, sent in message 1 by APs that support caching. One frame is enough.

Protecting management frames does not help here: it only makes it harder to force a reconnection.

What helps:

- A passphrase out of reach of dictionaries. A product must generate one per device, from a real random source, and never derive it from the serial number or MAC address. This was a common error in home routers.
- A distinct passphrase per client (`wpa_psk_file`), to limit the damage and to allow revocation.
- SAE, which removes the attack.

An audit test is simple: capture a handshake of *your own* network, and give your security team a day with it.
:::

## SAE gives the attacker one guess per attempt

![D45. SAE: commit, optional token, confirm](../diagrams/D45-sae-exchange.mmd)

::: notes
Simultaneous Authentication of Equals (SAE) is a password-authenticated key exchange, a variant of Dragonfly (RFC 7664). Both sides convert the password to a point on an elliptic curve, the password element (PWE), then run a Diffie-Hellman exchange that uses this point as its generator.

- *Commit*: a scalar and an element, which reveal nothing about the password
- *Confirm*: a proof that both sides computed the same secret

A listener learns nothing it can test offline. An active attacker can test one password per exchange, and each failure is visible to the AP. The PMK is new each time, so there is forward secrecy: the password, found later, does not open old captures.

SAE runs inside 802.11 Authentication frames, before association. In a debug log you see `sme_authenticate()` twice, for the commit and for the confirm. The usual 4-way handshake follows with the resulting PMK.

What SAE does not solve: anybody who knows the password can still impersonate the AP. SAE-PK binds the password to a public key and closes that gap for public places, but few clients support it. In hostap it is a build option, `CONFIG_SAE_PK`.
:::

## Hash-to-element, tokens, and password identifiers

- **Hash-to-element (H2E)**: direct computation of the PWE, no secret-dependent loop
- **Anti-clogging token**: proves the sender's address is reachable before the costly computation (`anti_clogging_threshold=5`)
- **Password identifiers**: several passwords on one network, one VLAN each

```ini
wpa_key_mgmt=SAE SAE-EXT-KEY
sae_pwe=1                    # 0: loop only (default), 1: H2E only, 2: both
sae_groups=19 20
sae_password=S3nsors-only|vlanid=30|id=sensors
ieee80211w=2
```

::: notes
The original method, *hunting-and-pecking*, tries values until one falls on the curve. The number of tries depends on the password, and Dragonblood (2019) showed that time and cache access reveal it. H2E computes the point in constant steps from the password and the network name. It can be prepared once per network, which also makes it faster.

The default in hostapd 2.12.2 is still the old loop (`sae_pwe=0`), for compatibility. Set 1 on a product whose clients you control, 2 otherwise. On 6 GHz, hostapd changes 0 to 2 by itself. With 2, hostapd rejects a client that announces H2E in its capabilities and does not use it: this is a downgrade check.

The token is a denial-of-service control. Beyond five open exchanges, `use_anti_clogging()` returns true, and the AP answers a commit with a token and status 76, without doing curve arithmetic. An attacker with several radios can still overload a small CPU, so test it.

Password identifiers require H2E since 2.12. The identifier was sent in the clear, which allowed tracking; 2.12 also adds identifiers that change, from the 802.11bi work.
:::

## Transition mode keeps the weakest option alive

- One network name, two methods: `wpa_key_mgmt=WPA-PSK SAE`, `ieee80211w=1`
- The passphrase is the same: an attacker who obtains a WPA2 handshake can guess it offline
- A forged WPA2-only AP attracts clients that accept both
- Management frame protection stays optional

::: pitfall
Transition mode protects the clients that use SAE. It does not protect the **password**.
:::

::: notes
Transition mode exists because no network can replace all its clients in one night. It is a migration tool, often left in place for ever.

The attack does not break SAE. The attacker creates an AP with the same name that offers only WPA2. A client configured for both may associate and send message 2 of the handshake. That message is enough for an offline guess. The real AP is never involved, and it sees nothing. The checks in the 4-way handshake do not help, because the attacker does not need the handshake to succeed.

Consequences for a design:

- Use a strong random passphrase as long as WPA2 remains, exactly as before.
- Better, use two names or two sets of passwords: old devices on a restricted network with WPA2, all others on SAE only.
- On a client you ship, allow only SAE if the network is known to support it: `key_mgmt=SAE`, `ieee80211w=2`.

For an audit, scan and look for networks that announce suites 2 and 8 together, then find out who still needs suite 2. hostapd reports `AKMSuiteSelector` for each station.
:::

## Two ways out of transition: announce it, or hide it

| | Transition Disable | RSN overriding |
|---|---|---|
| Idea | AP tells clients to stop accepting the old method | AP shows WPA2 to old clients, WPA3 in separate elements |
| Sent in | message 3, encrypted | beacons, separate vendor elements |
| hostapd | `transition_disable=0x01` | `rsn_override_key_mgmt=SAE` |
| Client | changes the stored profile | `rsn_overriding=1` |

::: notes
*Transition Disable* is a one-way switch. When all APs of a network support SAE, set the bit. Each client that connects then updates its profile and refuses WPA2 for this network from now on. The bitmap covers four transitions: WPA3-Personal (0x01), SAE-PK (0x02), WPA3-Enterprise (0x04), and Enhanced Open (0x08). wpa_supplicant reports it as `TRANSITION-DISABLE` and changes the network block; it writes the change to the file only if `update_config=1`. A manager that owns the profiles must handle the event itself, or the protection disappears at reboot. iwd has the `TransitionDisable` and `DisabledTransitionModes` profile entries.

*RSN overriding*, new in 2.12, solves another problem. Some old clients fail to connect when they see an unknown suite in the RSNE. The AP therefore keeps a pure WPA2 RSNE and places the modern parameters in additional elements that only recent clients read. The Wi-Fi Alliance name is WPA3-Personal Compatibility Mode. A second set, `rsn_override_key_mgmt_2`, is the one to use for Wi-Fi 7.

Overriding improves compatibility, not security. The passphrase is still exposed through WPA2, as on the previous slide. In wpa_supplicant 2.12.2 the option is off by default.
:::

## Enterprise moves the secret to a server

![D47. EAP-TLS through RADIUS: the AP relays, the ends decide](../diagrams/D47-eap-tls-radius.mmd)

::: notes
With 802.1X, each user or device has its own credential, and the AP never sees it. The Extensible Authentication Protocol (EAP) runs between the client and the RADIUS server. The AP carries messages, blocks all other traffic, and at the end receives a master session key (MSK). The PMK comes from the first bytes of the MSK, and the 4-way handshake proceeds as usual.

Two protected channels exist, and people confuse them. The TLS session is between client and server. The transfer of the MSK from the server to the AP uses RADIUS, whose protection rests on a shared secret and MD5. Put that segment on a separate network, in IPsec, or use RADIUS over TLS, of which hostap has preliminary support since 2.11.

EAP-TLS (RFC 5216, and RFC 9190 for TLS 1.3) uses certificates on both sides. Nothing in it can be guessed, and the client key can stay in a hardware module. For a fleet of devices it is the best choice, on condition that you plan the renewal of certificates and have a correct clock at boot.

The outer identity travels in the clear. Use `anonymous_identity` with only the realm.
:::

## Without certificate checks, 802.1X is an open door

```ini
network={
    ssid="corp"
    key_mgmt=WPA-EAP-SHA256
    ieee80211w=2
    eap=TLS
    anonymous_identity="anonymous@example.com"
    identity="sensor-0042@example.com"
    ca_cert="/etc/ssl/wifi/radius-ca.pem"
    domain_match="radius.example.com"
    client_cert="/etc/ssl/wifi/sensor.pem"
    private_key="pkcs11:token=wifi;object=sensor"
}
```

::: security
Two lines do the work: `ca_cert` says **who may sign**, `domain_match` says **which server**. With a public CA and no `domain_match`, anybody with a certificate is accepted.
:::

::: notes
If `ca_cert` is absent, wpa_supplicant accepts any server. The connection works, nothing appears wrong, and a rogue AP with a self-made certificate receives whatever the inner method reveals. This is the most common serious error in enterprise Wi-Fi.

Use a private certification authority dedicated to this purpose when you can. `domain_match` requires the full name, `domain_suffix_match` accepts subdomains. iwd has `EAP-TLS-CACert` and `EAP-TLS-ServerDomainMask`.

With password methods the effect is worse. In PEAP and TTLS the TLS tunnel is the only protection of the password exchange. A fake server receives an MSCHAPv2 challenge and response, which reduce to a DES computation, or with TTLS-PAP the password itself.

A device without a battery-backed clock boots in 1970, and all certificates are "not yet valid". Do not solve this with `tls_disable_time_checks=1` permanently. Store the last known time at shutdown, or use the build date as a minimum.

Lab L18 includes the negative test: a server with a wrong certificate must be rejected. Automate this test in your product. A positive test alone proves nothing.
:::

## EAP methods differ in what a fake server learns

| Method | Client proof | Remark |
|---|---|---|
| EAP-TLS | certificate | recommended for devices |
| PEAP-MSCHAPv2 | password | crackable without server validation |
| TTLS-PAP | password | server sees the password |
| TEAP | certificate, password, or both | user and machine in one session |
| 192-bit mode | certificate, EAP-TLS only | P-384, SHA-384, GCMP-256 |

::: pitfall
TEAP in hostap 2.12 follows RFC 9930 and is **not compatible** with earlier hostap versions. Upgrade both ends together.
:::

::: notes
*TEAP* (Tunnel EAP) can chain a machine and a user authentication in one tunnel. RFC 9930 (February 2026) replaced RFC 7170, because implementations had read the old text differently. According to its Section 1.1, the major change concerns the information of the cryptographic binding, and its Appendix D names the inner MSCHAPv2 key derivation as the largest technical change. Section 5 lists the inner methods known to interoperate: MSCHAPv2, TLS, and some sequences of both.

The hostap 2.12 ChangeLog announces protocol changes based on the RFC and warns that they are not compatible with previous versions. It does not detail which change breaks the exchange. The 2.12.2 build files still call TEAP experimental and keep it disabled (`#CONFIG_EAP_TEAP=y`). For production, prefer EAP-TLS, or test your exact pair of server and client.

*192-bit mode* (`WPA-EAP-SUITE-B-192`, suite 12) fixes the whole set: EAP-TLS with strong curves or RSA of at least 3072 bits, GCMP-256, BIP-GMAC-256, and mandatory PMF. The kernel must offer these ciphers, in the driver or in software. It serves regulated environments. It adds nothing if the certificate checks are missing.

wpa_supplicant 2.11 changed a default: PEAP now requires the inner authentication (`phase2_auth=1`). Module 20 explains why.
:::

## Enhanced Open encrypts, but does not authenticate

- Opportunistic Wireless Encryption (OWE, RFC 8110): Diffie-Hellman inside the association frames
- Each client gets its own key, without a password
- Stops the passive listener, **not** a rogue AP
- Transition: an open network points to a hidden OWE network

::: pitfall
Do not display OWE as "secure" in a user interface. The peer is encrypted and unknown.
:::

::: notes
On an open network, all traffic is readable by all. OWE adds one key exchange with no user action. The client sends a public key in the association request, and the AP answers with its own in the response. The result becomes the PMK for a normal 4-way handshake. PMF is required.

It solves the problem of the café listener, and no other. No identity is checked, so an attacker can run an AP with the same name, or stand in the middle of the exchange. The need for TLS, or a VPN, is unchanged.

In transition mode, two networks exist: an open one with a visible name, and an OWE one with a hidden name. A vendor element in each points to the other. In hostapd: `owe_transition_ssid` and `owe_transition_bssid`, or `owe_transition_ifname`. An attacker can of course remove the element from a forged beacon and get an open connection. On the client, `owe_only=1` refuses the open network.

On 6 GHz, open networks are not allowed, and transition mode does not exist: OWE is the minimum.

A captive portal still works with OWE. Its user is still not authenticated at the radio level.
:::

## PMF stops forged disconnections, after the handshake

```c
/* net/mac80211/rx.c, ieee80211_drop_unencrypted_mgmt(), Linux 7.3 */
/*
 * Permit unprotected deauth/disassoc frames
 * during 4-way-HS (key is installed after HS).
 */
if (!rx->key)
	return RX_CONTINUE;
```

- Then: unicast frames encrypted, group frames signed with the IGTK (BIP)
- A forged frame is dropped with `RX_DROP_U_UNPROT_UCAST_MGMT` and reported to the daemon
- **SA Query** answers the opposite case: a real peer that lost its keys

::: notes
Without PMF, any device in range can send a deauthentication in the name of the AP. With `ieee80211w=2`, the receiver discards it. In the lab results of this repository (`results/security-deauth-detect.txt`), a monitor detector counts such a burst.

The code on the slide shows the limit. Before the key is installed, no protection is possible, so an attacker who is fast enough can still disturb each connection attempt. PMF makes the attack much harder against an established connection, but it does not provide availability.

The *Security Association (SA) Query* solves a dilemma. An AP receives an unprotected association request from a client that is already connected. Is it an attack, or did the client reboot? The AP refuses with status 30 and a delay, and sends a protected query to the old session. A living client answers, and the forged request is ignored. No answer within `assoc_sa_query_max_timeout` (1000 time units by default) means that the session is dead. The client does the same when it receives an unprotected deauthentication, in `sme.c`.

Set `ieee80211w=2`. The value 1 is a transition value: old clients connect without protection.
:::

## Beacon protection covers what a connected client believes

- The AP signs beacons with the BIGTK: `beacon_prot=1` in hostapd **and** in the client's network block
- Stops: forged channel switch, forged power limits, forged traffic maps
- A bad beacon gives `RX_DROP_U_UNPROT_BEACON` and `CTRL-EVENT-UNPROT-BEACON`
- Off by default in hostap 2.12.2, needs driver support

::: notes
A beacon is a list of orders: change channel in three intervals, limit your power, wake up, use these access parameters. A connected client obeys. Without protection, one forged frame can send it to an empty channel or reduce its performance.

The mechanism is the same as for group management frames: a MIC in the Management MIC element, a key from message 3, a counter against replay. The key is known to all members, so a malicious client can still forge beacons. It protects against outsiders.

The check starts after the handshake. A client that selects a network cannot verify anything. After the connection, a valid beacon also confirms the network name to wpa_supplicant (`ssid_verified=1` in its status).

A related option, `ssid_protection=1`, places the network name in the 4-way handshake. It is a mitigation for the SSID Confusion attack (CVE-2023-52424), disabled by default in 2.12.2 because of its limited testing. Both sides must support it.

Look for the driver capability in `iw phy`: the extended features `BEACON_PROTECTION` and `BEACON_PROTECTION_CLIENT`.
:::

## OCV and SPP close two gaps in what is authenticated

| | Operating Channel Validation | SPP A-MSDU |
|---|---|---|
| Gap | the channel was never confirmed | one bit of the QoS header was not authenticated |
| Attack | relay between two channels | aggregation attack (CVE-2020-24588) |
| Fix | channel element in handshake, SA Query, FT | bit included in the CCMP/GCMP additional data |
| hostapd | `ocv=1` | `spp_amsdu=1` |
| Linux | build option `CONFIG_OCV` | since 6.9, driver support needed |

::: notes
*Operating Channel Validation* (OCV) targets the relay. An attacker who copies an AP on another channel wants the client there, while the real AP stays where it is. With OCV, both sides place their current channel in protected messages and compare. A difference ends the connection. It complicates the position needed by several attacks. It also breaks if a driver reports a wrong channel width, so test with your hardware. An attacker can still relay on the *same* channel, with more difficulty.

*Signaling and Payload Protected* (SPP) aggregated frames correct an old choice. The bit that says "this frame contains several packets" is in the QoS control field, and the standard told receivers to ignore it when computing the authentication data. An attacker could flip it and make the receiver split a packet at chosen places. With SPP, the bit is part of the additional authenticated data. In mac80211 this is the `spp_amsdu` parameter of `ccmp_gcmp_aad()`.

Both ends must announce support, so SPP does not help with old clients. The kernel therefore also contains a heuristic, `is_amsdu_aggregation_attack()`: it drops a frame whose first subframe begins with an LLC/SNAP header. The longterm branches of the time received it in 5.10.42 and 5.4.124.
:::

## Fast roaming caches a key somewhere

| Mechanism | What is reused | Where it lives |
|---|---|---|
| PMKSA caching | the PMK with **this** AP | client and AP |
| Opportunistic key caching | the PMK with **other** APs | shared by the APs (`okc=1`) |
| Fast transition (FT, 802.11r) | keys derived per AP | key holders in the network |
| FILS | EAP session keys | authentication server |

::: security
Each cache extends the life of a secret. Revoking a user means clearing the caches too.
:::

::: notes
*PMKSA caching* is always there: the client proposes a PMKID in the association request, and if the AP knows it, authentication is skipped. In 2.12.1 the cache was tightened so that an entry is only used with the AKM that created it.

*Opportunistic key caching* (OKC) assumes that APs of one network share the PMK. It is not in the standard, but it is widespread. A compromised AP gives the key for the others.

*Fast transition* builds a hierarchy: a first-level key stays with one holder, and each AP receives only its own second-level key. The handshake is embedded in authentication and reassociation. hostapd can distribute keys between APs (`r0kh`, `r1kh`), or derive them locally for PSK networks (`ft_psk_generate_local=1`). The inter-AP keys in the configuration file are as sensitive as the network password. `mobility_domain` groups the APs.

*FILS*, Fast Initial Link Setup, combines authentication, association, and even address configuration in very few frames. It is a build option, and few networks use it.

To revoke a user: remove the credential, clear the caches, then disconnect. hostapd accepts disconnection requests from RADIUS, and since 2.12.1 it also removes the fast-transition entries in this case.
:::

## Use GCMP-256 or CCMP-128, and delete the rest

| Cipher | Suite | Status |
|---|---|---|
| WEP | 1, 5 | broken; not built by default in hostap |
| TKIP | 2 | deprecated; `CONFIG_NO_TKIP=y` |
| CCMP-128 | 4 | baseline of WPA2 and WPA3 |
| GCMP-128 | 8 | mostly 60 GHz |
| GCMP-256 | 9 | Wi-Fi 7, 192-bit mode |
| CCMP-256 | 10 | rare |

::: notes
*WEP* uses the RC4 cipher with a short nonce and no real integrity. It falls in minutes. *TKIP* was a 2003 patch for WEP hardware. It limits the link to old rates: when mac80211 sees WEP or TKIP among the pairwise ciphers of an association, it refuses the modern modes and logs "WEP/TKIP use, limiting to legacy".

*CCMP* is AES in counter mode with a CBC-MAC. It is solid. *GCMP* has the same security level per key size, and parallelizes better, which matters at several gigabits per second. It is less forgiving: a repeated nonce reveals the authentication key.

Check the *group* cipher as well. If one TKIP client is allowed, the group cipher becomes TKIP for all, and all broadcast traffic uses it. A mixed "WPA/WPA2" setting has this effect.

Group management frames use a separate cipher: BIP-CMAC-128 by default (`AES-128-CMAC`, suite 6), or BIP-GMAC-256 (suite 12) with the 256-bit set.

If the hardware does not support a cipher, mac80211 does it in software. The connection works, and the throughput collapses. `iw phy` lists "Supported Ciphers". Compare with what the network requires before choosing a module.
:::

## Each key lives in several places

| Secret | Daemon | Kernel | Firmware or hardware |
|---|---|---|---|
| Password, private key | file, or PKCS#11 reference | no | secure element, if used |
| PMK | memory | with handshake offload | with handshake offload |
| KCK, KEK | memory | in transit | with GTK rekey offload |
| TK, GTK | memory | `struct ieee80211_key` | key table of the chip |
| IGTK, BIGTK | memory | `struct ieee80211_key` | often in software |

::: notes
The table answers the auditor's question: "where can this key be read?"

*Daemon*: `struct wpa_sm` keeps keys in process memory. hostap clears buffers with `forced_memzero()` after use, but a core dump or a debug log with `-K` contains everything. Disable core dumps for the daemons.

*Kernel*: mac80211 keeps the key even when the hardware does the encryption, because it needs it for a reset or for a frame the hardware cannot handle. Root can read it through debugfs.

*Firmware*: with `NL80211_CMD_SET_REKEY_OFFLOAD`, the KEK and KCK go to the chip, so that it can answer a group rekey while the host sleeps. With full 4-way handshake offload, the PMK goes there too. The firmware is then part of your trust base. It is generally closed and rarely updated.

The transfer between host and chip crosses a bus. On SDIO and USB, the keys pass in the clear on wires that can be probed. This needs physical access to the board, which some threat models include.

A hardware-bound private key (EAP-TLS with PKCS#11) is the only long-term secret in the table that never appears in memory. Module 20 returns to storage.
:::

## 6 GHz and Wi-Fi 7 remove the old options

| | 6 GHz | Wi-Fi 7 multi-link |
|---|---|---|
| Personal | SAE with H2E, no PSK | SAE-EXT-KEY, GCMP-256 |
| Open | OWE only | OWE with GCMP-256 |
| PMF | required | required |
| Beacon protection | recommended | required |

```text
$ hostapd six.conf          # op_class=131, wpa_key_mgmt=WPA-PSK
Management frame protection is required in 6 GHz
1 errors found in configuration file 'six.conf'
$ hostapd six.conf          # the same with ieee80211w=2
Invalid AKM suite for 6 GHz
1 errors found in configuration file 'six.conf'
```

::: notes
The 6 GHz band has no old clients, so the Wi-Fi Alliance could forbid the past. hostapd enforces it in `hostapd_config_check_bss_6g()`: RSN only, PMF required, no PSK, no WEP or TKIP. wpa_supplicant applies the same filter when it examines scan results. The output on the slide is real.

*Sources and their limits.* The 6 GHz column is confirmed by the hostap code, except for "OWE only", which follows from the refusal of anything but RSN. "Recommended" for beacon protection is an engineering advice of this course. The Wi-Fi 7 column could **not** be read in the primary document: the WPA3 Specification is behind a login on the Wi-Fi Alliance site. It relies on the public WPA3 guide of Cisco Meraki, which cites version 3.4 of the specification, and on the SSID Confusion paper, which cites the 802.11be amendment for beacon protection. The same guide notes that GCMP-256 with 802.1X is required by the standard but not strictly enforced by many products. Get the current specification before a certification.

hostap itself does not impose GCMP-256 or suite 24 for multi-link. For links that belong to a multi-link AP it only removes WEP and TKIP. A configuration that works in the lab may therefore fail certification, or be refused by other clients.

All links of a multi-link connection share one PTK. Group keys are different on each link.
:::

## 802.11bi starts to protect the frames before the handshake

- Enhanced Privacy Protection Key Exchange (**EPPKE**): a key from the Authentication frames
- Then: encrypted association request and response
- PMKSA caching privacy: a new PMKID after each use
- EAP inside Authentication frames
- hostap 2.12: build options `CONFIG_ENC_ASSOC`, `CONFIG_PMKSA_PRIVACY`, `CONFIG_IEEE8021X_AUTH`
- Linux: `NL80211_AUTHTYPE_EPPKE` since 7.0

::: security
Experimental and still changing: use it in a lab only.
:::

::: notes
Association frames reveal a lot: the exact capabilities, which form a fingerprint of the device, the network name, and a PMKID that is constant during the life of the cache. A listener can recognize a device in spite of a random MAC address. The privacy amendment, IEEE 802.11bi, works on these leaks.

The idea is to obtain a key earlier. With EPPKE, the Authentication frames contain a key exchange, so the association frames that follow can be encrypted. mac80211 marks such a station as an EPP peer (`sta.epp_peer`), and `ieee80211_drop_unencrypted_mgmt()` then drops an unprotected association frame from it.

In hostapd, the options are `assoc_frame_encryption`, `pmksa_caching_privacy`, and `eap_using_authentication_frames`, all disabled by default. The comments refer to draft D4.0.

The hostap build file says so clearly: do not enable for production use. More parsing before authentication also means more exposed code.

Do not promise "privacy" on a product sheet for this. The feature needs both sides, and MAC randomization remains the first measure.
:::

## Audit a connection from both ends

```text
# wpa_cli -i wlan1 status
wifi_generation=4
pairwise_cipher=GCMP-256
group_cipher=GCMP-256
key_mgmt=SAE-EXT-KEY
pmf=2
mgmt_group_cipher=BIP-GMAC-256
sae_group=20
sae_h2e=1
wpa_state=COMPLETED
ssid_verified=1
bigtk_set=1
[...]
# hostapd_cli all_sta
flags=[AUTH][ASSOC][AUTHORIZED][SHORT_PREAMBLE][WMM][MFP][HT]
dot11RSNAStatsSelectedPairwiseCipher=00-0f-ac-9
AKMSuiteSelector=00-0f-ac-24
[...]
```

::: notes
Real output of the lab image, shortened at the marks. It shows the strongest personal profile of this module on a simple Wi-Fi 4 link: security does not depend on the generation.

Read it as an auditor:

- `key_mgmt` and `AKMSuiteSelector` agree: suite 24. A WPA2 client would show suite 2.
- `pmf=2` on the client and `[MFP]` on the AP: management frames are protected.
- `sae_h2e=1` and `sae_group=20`: no loop, P-384 curve.
- `bigtk_set=1`: beacons are verified. `ssid_verified=1`: the name was confirmed.

A configuration file states an intention. Only the result of the negotiation tells what is in use. Collect these lines from every client during a pilot, and count the AKM values: when suite 2 has disappeared, transition mode can go.

On a client managed by iwd, `iwctl station wlan0 show` gives the security type, and the `StationDiagnostic` D-Bus interface gives the AKM and the ciphers.
:::

## Source walk: the life of a key

| Step | Function | File |
|---|---|---|
| 1 | `sae_prepare_commit_pt()`, `sae_process_commit()` | hostap `src/common/sae.c` |
| 2 | `handle_auth_sae()` | hostap `src/ap/ieee802_11.c` |
| 3 | `SM_STATE(WPA_PTK, PTKSTART)` | hostap `src/ap/wpa_auth.c` |
| 4 | `wpa_supplicant_process_3_of_4()` | hostap `src/rsn_supp/wpa.c` |
| 5 | `nl80211_new_key()` | `net/wireless/nl80211.c` |
| 6 | `ieee80211_key_link()` | `net/mac80211/key.c` |
| 7 | `ccmp_gcmp_aad()` | `net/mac80211/wpa.c` |

::: notes
Suggested questions for the walk:

1. Find where the password element is precomputed (`pt`), and where the result is cleared.
2. Look at the number of checks before any curve operation. Where is the token verified?
3. The hostapd state machine follows the figures of the standard. Find the retransmission timer and the counter that limits it.
4. This function is long because each check answers a past attack. Find the comparison of the RSNE with the beacon, the replay counter, and the order in which the keys are installed.
5. cfg80211 validates lengths and indexes for all drivers here, with the help of `cfg80211_validate_key_settings()`.
6. Find `ieee80211_key_identical()`, and the assignment of `key->color`, a unique number used against the mixed-key fragment attack.
7. See which header bits are masked before authentication, and what `spp_amsdu` changes.

The functions of steps 5 to 7 are in-kernel API or static, and can change between releases. The nl80211 commands and attributes are stable UAPI.
:::

## Common mistakes

- Transition mode left in place for years
- `ca_cert` missing, or a public CA without `domain_match`
- `ieee80211w=1` read as "PMF is on"
- `beacon_prot=1` on the AP only, or never verified
- OWE presented as authenticated
- Upgrading only one side of a TEAP deployment
- One passphrase derived from a serial number

::: notes
All of these are invisible in normal use: the network works. Security configuration needs negative tests, that is, tests in which the connection must fail:

- a client with only WPA2 against an SAE-only network
- a server certificate from another authority, and one with another name
- a client without PMF
- a forged deauthentication during a transfer, on simulated radios only

**Lab L18: deploy WPA3-SAE and EAP-TLS.** You build both networks in the virtual machine, verify the negotiated parameters from both ends as on the audit slide, and then present an invalid server certificate. The check passes only if the client refuses it. Take note of the event the client logs: `CTRL-EVENT-EAP-TLS-CERT-ERROR` is the one your product must report to its user or to its cloud.
:::

## Summary and review questions

- Nearly all protection starts at the end of the 4-way handshake
- SAE removes the offline guess; certificates remove the rogue AP
- PMF, beacon protection, OCV, and SPP each close one gap
- 6 GHz and Wi-Fi 7 make the strong options mandatory

1. Why does transition mode expose the password?
2. What does installing a key twice break?
3. Which two settings authenticate a RADIUS server?
4. What does OWE leave open?
5. Who can forge a protected beacon?
6. What changed for TEAP in hostap 2.12?

::: notes
1. A client that accepts both methods can be drawn to a forged WPA2 AP. Message 2 of the handshake then allows an offline guess of the common passphrase.
2. The packet number restarts, so a nonce is used twice with one key. Replay protection is lost, contents leak, and with GCMP frames can be forged.
3. `ca_cert` (the authority) and `domain_match` or `domain_suffix_match` (the name). Both are needed with a public authority.
4. The identity of the AP: a rogue AP or an active attacker in the middle is not detected.
5. Any member of the network, since the BIGTK is shared by all clients. An outsider cannot.
6. It implements changes from RFC 9930 and does not interoperate with older hostap versions. It is still experimental and not built by default.
:::
