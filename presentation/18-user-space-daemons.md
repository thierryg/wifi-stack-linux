---
module: 18
title: User-space daemons
part: V
minutes: 90
slides: 20
labs: L17
kernel: 7.3
---

## Which daemon should own the connection?

After this module you can:

- name the part of wpa_supplicant, hostapd, or iwd behind a behavior
- control and monitor a daemon from a program
- predict when a station roams, and why it does not
- choose, build, and integrate a daemon for a product

::: notes
The kernel can scan, authenticate, and associate, but it never decides to. The choice of a network, the credentials, and the key handshakes belong to a daemon. That daemon also holds the long-term secrets and parses frames from strangers, so the way it is built, started, and controlled is a security decision as much as an integration one.

Three code bases matter on Linux. *wpa_supplicant* is the reference client. *hostapd* is the reference access point (AP) daemon and shares most of its source with wpa_supplicant; together they form the *hostap* project. *iwd* is an independent client with a different philosophy.

Everything in this module was checked in hostapd 2.12.2, wpa_supplicant 2.12.2, and iwd 3.12. The 2.12.1 and 2.12.2 releases of December 2026 contain security fixes, so treat 2.12.2 as the minimum for new products.

One rule to announce now: *one interface, one owner*. Two daemons that drive the same netdev undo each other's work, and the symptoms look like a driver bug.
:::

## wpa_supplicant is one thread around an event loop

![D41. wpa_supplicant internals: control on the left, state machines in the middle, driver on the right](../diagrams/D41-wpa-supplicant-internals.dot)

::: notes
`eloop_run()` in `src/utils/eloop.c` waits on file descriptors, timers, and signals, and calls one handler at a time. There are no locks because there is no concurrency. The consequence is practical: any handler that blocks stops everything. A slow smart card or an external password lookup delays EAPOL answers, and the access point times out.

Read the diagram as a loop. Kernel events arrive on netlink sockets, are decoded by `driver_nl80211_event.c`, and enter the core through `wpa_supplicant_event()`, a function pointer that leads to `supplicant_event()` in `events.c`. The core updates its state, may ask a state machine to act, and the result leaves through a driver operation.

The state machines are separate objects:

- `struct wpa_sm`: the station side of the 4-way and group handshakes
- `struct eapol_sm`: the 802.1X supplicant and its controlled port
- `struct eap_sm`: the Extensible Authentication Protocol (EAP) peer and its current method

`wpa_state` in the output of `wpa_cli status` is the state of the whole, from `WPA_DISCONNECTED` to `WPA_COMPLETED` (`src/common/defs.h`). It tells you at once which box of the diagram to look into.
:::

## The driver decides where the SME runs

| | Daemon SME | Driver SME |
|---|---|---|
| Typical device | mac80211 (SoftMAC) | full-MAC firmware |
| Flag | `WPA_DRIVER_FLAGS_SME` | flag absent |
| Commands | `NL80211_CMD_AUTHENTICATE`, `NL80211_CMD_ASSOCIATE` | `NL80211_CMD_CONNECT` |
| Roaming | daemon decides | firmware may decide |
| SAE | in `sme.c` | offloaded, or `NL80211_CMD_EXTERNAL_AUTH` |

::: notes
The station management entity (SME) sequences authentication and association. With a mac80211 driver, wpa_supplicant runs it in `sme.c`: `sme_authenticate()`, then `sme_event_auth()`, then `sme_associate()`. With a full-MAC device, the firmware does both steps after one `NL80211_CMD_CONNECT`.

The distinction explains many "same daemon, different behavior" reports. On a full-MAC device the firmware can roam alone and report it afterward with `NL80211_CMD_ROAM`. The background scan module and the roaming thresholds of wpa_supplicant then have little or no effect.

Simultaneous Authentication of Equals (SAE) shows the third case. Firmware that does not implement SAE asks for help: the kernel sends `NL80211_CMD_EXTERNAL_AUTH`, wpa_supplicant performs the exchange in `sme_handle_external_auth_start()`, and reports the result with the same command.

All of this sits behind `struct wpa_driver_ops` in `src/drivers/driver.h`, implemented for Linux by `wpa_driver_nl80211_ops`. The first lines of a debug log list the capability flags the driver reported. Read them before blaming the configuration.
:::

## hostapd reuses the same code for the other side

- `struct hapd_interfaces` → `struct hostapd_iface` (one radio) → `struct hostapd_data` (one BSS)
- One file can declare many BSSs: `interface=`, then one `bss=` per extra network
- Authenticator: `src/ap/wpa_auth.c`, states `PTKSTART`, `PTKINITNEGOTIATING`, `PTKINITDONE`
- 802.1X: relay to RADIUS, or the built-in EAP server (`eap_server=1`)
- Dynamic policy per station: VLAN, PSK, SAE password

::: notes
hostapd and wpa_supplicant are two front ends over a common `src/` tree: drivers, element parsers, crypto wrappers, EAP. This is why wpa_supplicant can run an access point itself when built with `CONFIG_AP`, which is how P2P groups and simple tethering work. It is also why a parser bug usually affects both programs, and why both must be updated together.

The object model follows the hardware. A radio has one channel, so channel, width, and country live in `struct hostapd_iface`. Name, security, and station table are per basic service set (BSS), in `struct hostapd_data`. Since 2.12, basic, supported, and beacon rates are per BSS as well.

For 802.1X, hostapd is a relay: it moves EAP messages between EAPOL frames and RADIUS attributes, without understanding the method. The integrated EAP server exists for small deployments and for labs, including ours. Per-station data such as `Tunnel-Private-Group-ID` comes back in the RADIUS answer and selects a VLAN when `dynamic_vlan` is set.

RADIUS itself needs protection. hostapd 2.12.2 requires the Message-Authenticator attribute by default (`radius_require_message_authenticator=1`). Do not turn it off to please an old server.
:::

## iwd moves crypto to the kernel and does the network too

- Built on the Embedded Linux Library (ELL): main loop, D-Bus, netlink, TLS
- Ciphers and hashes through `AF_ALG` sockets, keys through `keyctl()`
- No central network list: one file per network in `/var/lib/iwd`
- `EnableNetworkConfiguration=true` adds addresses, routes, and DNS
- Station, AP, ad hoc, and P2P modes, all over D-Bus

::: notes
iwd was written for clients with a graphical or remote user interface. It has almost no configuration, no text control socket, and no OpenSSL. ELL is a small library included in the release tarball, and it uses the kernel for primitives: `ell/cipher.c` and `ell/checksum.c` open `AF_ALG` sockets, `ell/key.c` uses the kernel keyrings. EAP-TLS therefore needs kernel options that a minimal embedded configuration often lacks, such as the user-space crypto API and asymmetric keys. When one is missing, iwd prints the list at startup.

Network profiles are files named after the network and its security: `Office.psk`, `eduroam.8021x`, `Cafe.open`. iwd watches the directory, so provisioning is a file copy. The files hold secrets in clear by default. `SystemdEncrypt` encrypts them with a key provided by systemd, and the manual still calls that option highly experimental.

With network configuration enabled, iwd runs its own DHCP client right after the handshake, and keeps the address across a roam. That removes one daemon from a small image. Do not enable it when NetworkManager or systemd-networkd manages the same interface.
:::

## Each control interface is a security boundary

![D42. Who talks to which daemon, and over what](../diagrams/D42-daemon-control-interfaces.mmd)

::: notes
Whoever can write to a control interface can add a network or move the device to another one. Treat each arrow into a daemon as a privileged API.

- *UNIX socket*: access is a matter of file permissions (`ctrl_interface`, `ctrl_interface_group`). A member of the group has everything: there is no permission per command. The UDP variant (`CONFIG_CTRL_IFACE=udp`) must not be in a production image.
- *D-Bus*: a bus policy decides. The one shipped by wpa_supplicant only allows root, the one of iwd also the groups `wheel` and `netdev`. Do not widen it: `AddNetwork` and `SelectNetwork` are enough to reach a hostile network. Changes arrive as `PropertiesChanged` signals.
- *ubus*: OpenWrt patches hostap for it. It is not upstream.

D-Bus suits a long-lived manager with typed objects: `Interface`, `Network`, and `BSS` in wpa_supplicant (`-u`), `Station`, `Network`, and `KnownNetwork` in iwd. The text socket suits scripts and images without a bus.

iwd asks for secrets through an *agent*: it calls `RequestPassphrase` on an object registered by the user interface. Without an agent, a connection to an unknown protected network fails at once. `SignalLevelAgent` reports threshold crossings, better than polling. Explore with `busctl --system introspect`.
:::

## The control socket is a text protocol

```python
import os, socket, sys
s = socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM)
s.bind(f"/tmp/wpa-ev-{os.getpid()}")      # the daemon replies here
s.connect(sys.argv[1])                    # /run/wpa_supplicant/wlan0
for cmd in ("PING", "ATTACH"):
    s.send(cmd.encode())
    print(cmd, s.recv(4096).decode().strip())
while True:
    print(s.recv(4096).decode())          # <3>CTRL-EVENT-...
```

```text
PING PONG
ATTACH OK
```

::: notes
The client must bind its own address, because the daemon answers with a datagram to that path. Forgetting the `bind()` is the classic mistake: commands are sent and no answer ever arrives. A daemon in a systemd unit with `PrivateTmp=yes` does not see your `/tmp`, so its answers are lost too. Put client sockets under `/run` in that case.

`ATTACH` subscribes the socket to unsolicited messages. Each one starts with a priority in angle brackets. Use one socket for events and another one for commands, otherwise an event may arrive when you expect an answer.

The events that matter for a product, all defined in `src/common/wpa_ctrl.h`:

- `CTRL-EVENT-CONNECTED`, `CTRL-EVENT-DISCONNECTED` (with `reason=` and `locally_generated=1`)
- `CTRL-EVENT-SSID-TEMP-DISABLED`: repeated failures, with a reason such as `WRONG_KEY`
- `CTRL-EVENT-ASSOC-REJECT`, `CTRL-EVENT-AUTH-REJECT`
- `CTRL-EVENT-BEACON-LOSS`, `CTRL-EVENT-SIGNAL-CHANGE`
- on hostapd: `AP-STA-CONNECTED`, `AP-STA-DISCONNECTED`, `DFS-RADAR-DETECTED`

The output on the slide comes from wpa_supplicant 2.12.2 started with only a global socket (`-g`). The C equivalent is the small `wpa_ctrl.c` client, meant to be copied into other programs. The protocol has no version number, but its commands have been stable for years.
:::

## Selection is priority first, then the scan order

- Networks are grouped by `priority`: the first group with a match wins
- Inside a group, the first matching BSS of the sorted scan results wins
- `wpa_scan_res_match()` filters: SSID, security, ignore list, rates, bands
- A failed BSS is **ignored for a while**, not forbidden

| Failures | 1-2 | 3 | 4 | 5 | 6 or more |
|---|---|---|---|---|---|
| Ignored for | 10 s | 60 s | 120 s | 600 s | 1800 s |

::: notes
`wpa_supplicant_pick_network()` walks the priority groups, and `wpa_supplicant_select_bss()` walks the scan results that `scan.c` has already sorted by signal-to-noise ratio and estimated throughput. Signal strength never beats priority: a weak network with priority 10 wins over an excellent one with priority 5.

Two independent penalties exist, and logs mix them:

- *Per BSSID*: `wpa_bssid_ignore_add()`, with the durations of the slide. It changes the order in which access points are tried. If nothing else is available, the list is cleared and the scan results are examined again.
- *Per network*: `wpas_auth_failed()` disables the whole network for 10 seconds, then 20, 30, 60, 90, 120, and finally 300 seconds after more than 50 failures. The event is `CTRL-EVENT-SSID-TEMP-DISABLED`. With 802.1X, a random delay is added so that a fleet does not hammer a RADIUS server in step.

iwd has one list, in `src/blacklist.c`: 60 seconds at first, multiplied by 30 on each new failure, up to one day. The values are configurable in the `[Blacklist]` group. For an unattended device with a single access point, one day is long. Test that case.
:::

## Roaming starts with a scan somebody has to request

- wpa_supplicant scans while connected **only** if `bgscan` is set: `bgscan="simple:30:-65:300"`
- Below the threshold: every 30 s. Above it: every 300 s
- iwd starts at -70 dBm on 2.4 GHz and -76 dBm on 5 GHz (`RoamThreshold`, `RoamThreshold5G`)
- The AP can ask: BSS Transition Management (802.11v)

::: pitfall
Without `bgscan`, a station keeps a dying link until it breaks, next to a better access point.
:::

::: notes
This is the most frequent cause of "it does not roam". The default configuration of wpa_supplicant contains no background scan, because scanning costs airtime, latency, and energy, and a device that never moves does not need it. `bgscan_simple.c` programs a connection quality threshold in the driver and changes its interval when the threshold is crossed. `learn` adds a memory of the channels where the network was seen, and needs `CONFIG_BGSCAN_LEARN`.

NetworkManager sets a background scan by itself for some profiles, so results differ between a desktop and your board with the same daemon version.

iwd has thresholds built in. When the signal falls below, `station_start_roam()` tries known frequencies first, from neighbor reports (802.11k), and only then runs a full scan. A lower *critical* threshold applies to devices pinned to an access point with `Affinities`.

A BSS Transition Management request from the AP is only a suggestion. wpa_supplicant handles it in `wnm_sta.c` if built with `CONFIG_WNM`, evaluates the candidates, and answers with an accept or a reject.
:::

## A candidate must be clearly better to win

`wpa_supplicant_need_to_roam_within_ess()`:

1. estimated throughput 5000 kbit/s higher: **roam**
2. current signal better, no large throughput gain: stay
3. current signal-to-noise ratio above `GREAT_SNR`: stay
4. otherwise compare the signal gap with a minimum difference: 5 dB on a strong link, down to 1 dB on a very weak one, corrected by throughput and band

::: notes
The function is a set of hysteresis rules, because roaming has a cost: a data gap, and the risk of oscillating between two access points. It polls the driver for the current signal, since the value in the scan results may come from another antenna or be old.

The order matters. Estimated throughput comes first: it accounts for bandwidth and generation, so a wide 5 GHz channel wins over a slightly stronger 2.4 GHz one. The minimum difference then depends on how bad the current link is, between 5 dB above -70 dBm and 1 dB below -85 dBm. A throughput advantage of the current BSS raises it, an advantage of the candidate lowers it.

Each decision is written to the control interface as `CTRL-EVENT-DO-ROAM` or `CTRL-EVENT-SKIP-ROAM`, with levels, estimates, and the computed difference. Collect those two events during a site walk: they explain every decision without a debug log.

To disable the logic, build with `CONFIG_NO_ROAMING` or pin `bssid=` in the network block. An external manager can force a move with the `ROAM <bssid>` command.
:::

## A roam is a new association with a gap in the middle

![D43. Roaming: the decision is in the daemon, the gap starts in the kernel](../diagrams/D43-roaming.mmd)

::: notes
Follow the data, not the control frames. Traffic stops when `ieee80211_mgd_auth()` finds that the interface is still associated: it leaves the current access point before it authenticates with the next one, and logs "disconnect from AP ... for new auth to ...". Traffic resumes when the port is authorized. Everything in between is the gap.

What fills the gap, and how to shrink it:

- *Authentication*: two frames for open system, four for SAE, which adds elliptic curve computations. A cached pairwise master key (PMKSA caching) avoids them.
- *EAP*: many round trips to a RADIUS server. PMKSA caching or opportunistic key caching avoids them.
- *4-way handshake*: Fast BSS Transition (802.11r) folds it into the authentication and reassociation frames. It needs `CONFIG_IEEE80211R`.

An IP-level gap may follow if the user-space stack restarts DHCP or drops the address when the carrier flaps. In systemd-networkd, `IgnoreCarrierLoss=` accepts a short time span for this purpose.

Module 19 covers the caching mechanisms and their security cost. On a multi-link device a link can change without a roam at all, see Module 12.
:::

## EAPOL belongs on nl80211, next to the keys

```c
/* wpa_supplicant/wpas_glue.c, wpa_supplicant 2.12.2, abridged */
if (wpa_s->drv_flags & WPA_DRIVER_FLAGS_CONTROL_PORT) {
	int encrypt = wpa_s->wpa &&
		wpa_sm_has_ptk_installed(wpa_s->wpa);

	return wpa_drv_tx_control_port(wpa_s, dest, proto, buf, len,
				       !encrypt);
}

if (wpa_s->l2) {
	return l2_packet_send(wpa_s->l2, dest, proto, buf, len);
}
```

- Older path: a packet socket for `ETH_P_EAPOL` on the netdev
- Newer path: `NL80211_CMD_CONTROL_PORT_FRAME`, with an ACK report

::: notes
With a packet socket, EAPOL frames and key commands travel on two unrelated channels. During a rekey this creates races: message 4 can leave after the new key is installed and be encrypted with it, or message 1 can be delivered before the association event. The control port puts frames and keys on the same netlink socket, in order, and tells the driver explicitly whether to encrypt.

There is a security side. A packet socket sees any frame with the right EtherType, encrypted or not. The nl80211 path tells the daemon whether the frame was protected, so that it can discard clear-text EAPOL once a key is in place.

wpa_supplicant decides from the capabilities of the driver, and still opens a packet socket when the receive side is not supported (`wpas_eapol_needs_l2_packet()`). iwd has the same choice in `ControlPortOverNL80211`, enabled by default, with a driver quirk list for devices that announce the feature and get it wrong.

Practical consequence: `tcpdump -i wlan0 ether proto 0x888e` may show nothing on a modern system although the handshake works. Capture on a monitor interface, or trace nl80211.
:::

## The integration layer decides which daemon you get

| Manager | Daemon | Interface | Note |
|---|---|---|---|
| NetworkManager | wpa_supplicant, or iwd | D-Bus | `wifi.backend=iwd`, documented as experimental |
| systemd-networkd | none | reads nl80211 | matches `SSID=`, `WLANInterfaceType=`; start the daemon yourself |
| ConnMan | wpa_supplicant, or iwd | D-Bus | small embedded images |
| OpenWrt netifd | patched hostapd and wpa_supplicant | ubus | configuration in `/etc/config/wireless` |

::: notes
NetworkManager owns the profiles, and pushes them to the daemon at each activation. A `wpa_supplicant.conf` that you edit by hand is ignored in that setup. To exclude an interface that hostapd manages, declare it in `unmanaged-devices`.

systemd-networkd configures IP only. It learns the SSID from the kernel, so a `.network` file can match on it, but it never authenticates. The usual pair is `wpa_supplicant@wlan0.service`, provided by distributions, or iwd without its own network configuration.

OpenWrt is a case apart: `netifd` generates the configuration, and its hostap package carries patches and scripts (`wpa_supplicant.uc`, `hostapd.uc`). Behavior there does not always match the upstream release with the same number. Report bugs to the right project.

The ConnMan row is from general knowledge of that project and was not checked in its current source. The other rows come from the project documentation or source, read in December 2026.

Whatever the choice, order matters at boot: rfkill, regulatory data, firmware, then the daemon. Module 23 treats this.
:::

## The build configuration is a security control

| wpa_supplicant 2.12.2, x86-64, `-Os`, stripped | Code (`text`) | Libraries |
|---|---|---|
| `defconfig` without WEXT | 2685 kB | libnl, OpenSSL, D-Bus |
| Client: PSK, SAE, OWE, EAP-TLS, 802.11r | 905 kB | libnl, OpenSSL |
| Client: PSK, SAE, OWE | 752 kB | libnl, libcrypto |

::: embedded
Each option removed is flash, memory, and parser code that no attacker can reach.
:::

::: notes
These numbers were measured for this course with GCC, section garbage collection, and dynamic libraries. Yours will differ with architecture and compiler, but the ratio is the message: the default configuration is made for a general distribution and contains three times the code of a typical product client.

Start from an empty `.config` and add what the product needs. Good candidates to leave out: `CONFIG_WPS`, `CONFIG_P2P`, `CONFIG_AP`, `CONFIG_TDLS`, `CONFIG_WIFI_DISPLAY`, `CONFIG_INTERWORKING`, `CONFIG_DPP`, and old EAP methods (`MD5`, `LEAP`, `FAST`, `PWD`). `CONFIG_NO_TKIP=y` removes the Temporal Key Integrity Protocol, and `CONFIG_WEP` is already off by default. Never ship `CONFIG_TESTING_OPTIONS`: it adds commands that forge frames.

`CONFIG_TLS` selects the crypto library: OpenSSL, wolfSSL, GnuTLS, or an internal experimental implementation. Check that the one you choose supports your features. SAE with groups 19 and 20, the 192-bit mode, and hardware keys through PKCS#11 are not available everywhere. The TLS library is usually larger than the daemon, so share it with the rest of the image.

`CONFIG_NO_CONFIG_WRITE=y` is useful with a read-only root file system.
:::

## Provisioning is the first attack on your product

| Method | How the secret travels | Weak point |
|---|---|---|
| DPP (Easy Connect) | encrypted to a public key read from a QR code | needs support on both sides |
| SoftAP and web page | over a temporary network | open network, or a password printed on the box |
| Bluetooth LE | proprietary protocol | "Just Works" pairing is not authenticated |
| Factory image | written in production | one secret for the whole fleet |

::: notes
Provisioning gives the first credentials to a device without a keyboard. It happens once, in an unknown place, and is often the weakest protocol of the product.

*Device Provisioning Protocol* (DPP), sold as Wi-Fi Easy Connect, is the clean answer. The device has a key pair, the QR code on its label holds the public key, and a phone or an access point acts as configurator. The configuration object is encrypted and authenticated. wpa_supplicant needs `CONFIG_DPP` and is driven by `DPP_*` commands (`README-DPP`); iwd exposes `net.connman.iwd.DeviceProvisioning`. A connector can even replace the shared passphrase. Expect fallbacks, since not all phones support it.

*SoftAP* works everywhere. Protect it with a per-device password, start it only after a physical action, stop it on a timer, and authenticate the web page beyond "same network".

*Bluetooth LE* is comfortable for the user. Bind the exchange to something printed on the device, with a password-authenticated key exchange above the link, since the pairing itself may offer nothing against an active attacker.

In all cases, log the provisioning, allow only one at a time, and erase the credentials at factory reset.
:::

## WPS trades eight digits for your passphrase

- The PIN is checked in **two halves**: about 11,000 guesses instead of 100 million
- Success returns the network passphrase itself
- Push button: any device in range can join during the window
- Not usable with SAE-only networks, not allowed on 6 GHz

::: security
Leave `CONFIG_WPS` out of the build. In 2.12.2 it is off in the hostapd `defconfig`, and **on** in the wpa_supplicant one.
:::

::: notes
Wi-Fi Protected Setup (WPS) had a reasonable goal, and a protocol error that cannot be corrected in the field. The registrar confirms the first four digits before the last four. The eighth digit is a checksum. The search therefore needs at most 10,000 plus 1,000 attempts instead of 100 million. Some access points also generated their nonces badly, which allows an offline computation after a single exchange ("pixie dust").

Lockout reduces the speed but gives an easy denial of service, and many devices reset their counter at reboot. hostapd has `ap_setup_locked=1`, which refuses external registrars, but the parser and state machine remain exposed.

The attack surface goes beyond the PIN. WPS brings its own attributes, an EAP method, and optionally an HTTP and UPnP server (`CONFIG_WPS_UPNP`), all reachable without credentials.

For an audit, look for the WPS element in a scan: `iw dev wlan0 scan` prints a `WPS:` block for each BSS that announces it. If your product must be compatible with push button, enable it by a physical action for two minutes, and refuse the PIN method entirely.
:::

## Choose by requirement, not by preference

| Requirement | wpa_supplicant 2.12.2 | iwd 3.12 |
|---|---|---|
| Wi-Fi 7 multi-link, AKM 24 | yes | not in the source |
| Enterprise methods | many, with PKCS#11 keys | main ones, PEM files |
| Mesh, DPP, P2P | yes | DPP and P2P, no mesh |
| Dependencies | libnl, a TLS library | kernel crypto, D-Bus |
| Roaming without tuning | needs `bgscan` | built in |
| IP configuration | external | optional, built in |

::: notes
The first row decides for many products. A search of the iwd 3.12 source finds no multi-link attribute, and its list of authentication suites (`src/ie.h`) stops at suite 18 (Enhanced Open): no SAE-EXT-KEY, the suite expected with Wi-Fi 7. iwd connects to a Wi-Fi 7 access point as an ordinary single-link station. Check again with a later release.

For a Wi-Fi 6 client with a simple user interface and a small image, iwd is attractive: few settings, good roaming, clean D-Bus API, one process including DHCP. Verify the required kernel options early.

For an access point, a mesh node, an enterprise client with a hardware token, or a Wi-Fi 7 product, use hostap.

Two criteria are easy to forget. *Certification*: the daemon must pass the tests your product needs, and module vendors generally validate with their own branch of wpa_supplicant. *Maintenance*: both projects publish security fixes, and somebody must follow them for the life of the product. A vendor fork based on an old release is the worst case: you inherit the bugs without the fixes.
:::

## Source walk: from a kernel event to a connection

| Step | Function | File |
|---|---|---|
| 1 | `eloop_run()` | `src/utils/eloop.c` |
| 2 | `supplicant_event()` | `wpa_supplicant/events.c` |
| 3 | `wpa_supplicant_pick_network()` | `wpa_supplicant/events.c` |
| 4 | `sme_authenticate()`, `sme_event_auth()` | `wpa_supplicant/sme.c` |
| 5 | `sme_associate()` | `wpa_supplicant/sme.c` |
| 6 | `wpa_supplicant_process_3_of_4()` | `src/rsn_supp/wpa.c` |
| 7 | `wpa_supplicant_key_neg_complete()` | `src/rsn_supp/wpa.c` |

::: notes
Open the files in this order with a debug log beside you, taken with `-dd`. Nearly every step prints a line whose text you can search in the source.

1. The loop wakes on the netlink socket. Find where `driver_nl80211.c` registers it.
2. `supplicant_event()` is a large switch on event types. Find `EVENT_SCAN_RESULTS`, `EVENT_AUTH`, and `EVENT_ASSOC`.
3. Read the selection loop, then `wpa_scan_res_match()`. The debug lines that start with three spaces and "skip" tell why each candidate was rejected.
4. For SAE, `sme_authenticate()` runs twice: once for the commit, once for the confirm.
5. The association elements are assembled here. This is the place to look when an access point rejects an association.
6. and 7. Module 19 details the handshake.

For iwd, the equivalent path is `src/station.c` (choice and roaming), `src/netdev.c` (nl80211 commands), and `src/eapol.c` (handshake).

Options that help: `-dd` for messages, `-t` for timestamps, `-K` to include keys, in a lab only. Since 2.12.2, more sensitive data is hidden without `-K`.
:::

## Common mistakes

- Two managers on one interface, for example NetworkManager and a manual wpa_supplicant
- No `bgscan`, then complaints about roaming
- Editing a configuration file the manager never reads
- A control client that never calls `bind()`, or mixes commands and events
- Shipping `defconfig`, with WPS, P2P, and unused EAP methods
- Reacting to `CTRL-EVENT-DISCONNECTED` by restarting the daemon

::: notes
The last one deserves a word. Products often contain a watchdog script that restarts wpa_supplicant, or even reloads the driver, a few seconds after a disconnection. It destroys the scan results, the PMKSA cache, and the back-off state, and turns a two-second roam into a thirty-second outage. Let the daemon work, watch the events, and intervene only when no progress has been made for a time you have measured.

To see who manages an interface, list the processes that hold a generic netlink socket (`ss -f netlink -p`), and look for control sockets under `/run/wpa_supplicant` and `/run/hostapd`.

**Lab L17: control the daemons by program.** You write a small monitor that attaches to the control interface, prints a timeline of connections, disconnections, and roams, and reacts to each. Two simulated access points share one network name, and their transmit power is changed to provoke the roam. The check reads your timeline.
:::

## Summary and review questions

- The daemon decides, the kernel executes, and firmware may do both
- Control interfaces are privileged APIs
- Roaming needs a scan, a clear winner, and a short gap
- The build configuration sets the size and the attack surface

1. When does `bgscan` have no effect?
2. Why does EAPOL over nl80211 remove a race?
3. What is the difference between an ignored BSSID and a temporarily disabled network?
4. Who can use the control socket?
5. Why is a WPS PIN worth 11,000 guesses?
6. Which requirement rules out iwd 3.12?

::: notes
1. When the firmware runs the SME and roams by itself, when `CONFIG_BGSCAN_SIMPLE` is not built, or when the network is pinned with `bssid=`. Also, only a connected station uses it.
2. EAPOL frames and key commands use the same netlink socket, so their order is preserved. The daemon also states whether each frame must be encrypted.
3. The first is per access point and changes the order of attempts (10 seconds to 30 minutes). The second is per network block, follows authentication failures, and stops all attempts for 10 to 300 seconds, plus a random part with 802.1X.
4. Any process allowed by the permissions of the socket directory and file, thus root and the members of `ctrl_interface_group`. There is no permission per command.
5. The protocol confirms the two halves separately, and the last digit is a checksum: 10,000 plus 1,000.
6. Multi-link operation, SAE-EXT-KEY, or mesh. None of them appears in its source.
:::
