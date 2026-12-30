# L. Hardening checklist

Each item says how to verify it. Modules 19 and 20 give the reasons; Lab L19 applies the list to an access point.

## Configuration: every product

- [ ] WPA3-Personal or WPA3-Enterprise. Transition mode only with an end date. *Check:* `iw dev wlan0 scan`, RSN element: AKM `SAE`, no `PSK`.
- [ ] Management frame protection required. *Check:* `ieee80211w=2`; the RSN element shows `MFP-required`.
- [ ] No TKIP, WEP, or WPS. *Check:* the scan shows neither a WPA element nor WPS.
- [ ] SAE hash-to-element. *Check:* `sae_pwe=1`, or `2` during a migration.
- [ ] Beacon protection when the hardware supports it. *Check:* `beacon_prot=1` in hostapd.
- [ ] Unique passphrase per device or per user: no shared factory secret.

## Configuration: enterprise clients

- [ ] Server certificate validated: `ca_cert` **and** `domain_match` or `domain_suffix_match`. *Check:* the client refuses a server that presents another certificate (Lab L18).
- [ ] EAP-TLS preferred; no PEAP or TTLS without certificate validation.
- [ ] Client key in a TPM, secure element, or OP-TEE rather than in a file.

## Kernel

- [ ] Only the driver, modes, and bus of the product are built (Appendix I).
- [ ] `CONFIG_CFG80211_WEXT`, `CONFIG_NL80211_TESTMODE`, and debugfs are off.
- [ ] Modules and kernel are signed; the boot chain verifies them.
- [ ] The IOMMU is active for a PCIe device, in strict mode. *Check:* `/sys/kernel/iommu_groups/`.
- [ ] A long-term kernel, updated at least monthly.

## Daemons

- [ ] hostapd and wpa_supplicant at the latest maintenance release (2.12.2 in December 2026).
- [ ] Reduced build: no WPS, no unused EAP method, no `CONFIG_TESTING_OPTIONS`.
- [ ] Sandboxed service: `CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_RAW`, `ProtectSystem=strict`, `NoNewPrivileges=yes`, system call filter. *Check:* `systemd-analyze security`.
- [ ] Control socket readable only by its group. *Check:* `ls -l /run/wpa_supplicant /run/hostapd`.
- [ ] Configuration files with secrets in mode 0600.

## Firmware

- [ ] Origin and license of each file recorded; hash in the SBOM.
- [ ] Update path tested, including rollback, and supplier advisories followed.
- [ ] Factory and RF test modes disabled in the shipped image.

## Network

- [ ] Wi-Fi clients in their own VLAN, with explicit rules toward the rest.
- [ ] Client isolation tested on the air and across APs, not only configured.
- [ ] Alerts on deauthentication floods, unknown BSSIDs with your SSID, and changes of the RSN element.
