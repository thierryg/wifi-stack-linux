# L04 trainer notes

**Timing.** 5 minutes for the topology, 15 to connect, 5 for the capture, 5 to decrypt. If a group is late, give it step 2 of the solution.

## Usual failures

- **`Device or resource busy` on `set channel`.** `wlan2` is still up and shares the radio. Set it down first.
- **Empty or truncated capture.** `tcpdump` was killed before its buffer was written. Use `--immediate-mode -U`, and wait for `listening on` before the traffic starts.
- **Nothing decrypts.** The capture started after message 1 of the handshake, or the SSID in the `uat` option is wrong. The SSID is part of the key derivation.
- **`rfkill: Cannot get wiphy information`** in the wpa_supplicant output is harmless: sysfs of the root namespace does not show the phy that moved.
- **Interface down after the move.** Moving a phy to another namespace closes its interfaces. The daemons bring them up again.

## Answers

- **hwsim0.** It shows ACK frames and the traffic of all channels: it is a tap on the simulated medium, not a radio.
- **Late sniffer.** Without the nonces, the passphrase alone is not enough. A reassociation produces a new handshake, and traffic from that point on can be decrypted.
- **WPA3.** SAE derives a fresh pairwise master key from an ephemeral exchange. Knowing the password does not reveal it (forward secrecy). To decrypt, export the key from the daemon.

`start/` starts the AP only and fails all seven criteria. The criterion "no ICMP is readable without the key" requires a non-empty capture, so an absent file does not pass.
