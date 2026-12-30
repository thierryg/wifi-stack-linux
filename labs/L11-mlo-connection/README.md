# L11. Set up an MLO connection

**Goal.** Build an access point MLD with two links, connect a station MLD to both, and read the per-link statistics that prove each link carried frames.

**Duration.** 35 minutes. **Module.** 12.

## Needs

- Docker and the `wifi-course/lab:7.3` image
- hostapd and wpa_supplicant built with `CONFIG_IEEE80211BE=y` (the lab image is)
- `include/uapi/linux/nl80211.h` of Linux 7.3: `NL80211_ATTR_STA_DUMP_LINK_STATS`, and `net/wireless/nl80211.c`, `nl80211_dump_station()`
- The lab's `mlo-stats.py`, and the interface debugfs file `active_links`

This lab runs entirely in the VM: `mac80211_hwsim` with `radios=2 channels=2 mlo=1`. hwsim behaves like an STR device, sending frames alternately on all active links without interference between them. The control plane is real: association, keys, address translation, activation, and statistics. Nothing about time is real: throughput gain, switching delay, and link alignment cannot be studied here.

::: security
The network uses SAE-EXT-KEY, GCMP-256, BIP-GMAC-256, and `beacon_prot=1`. Beacon protection is not optional for MLO: link removal and TID-to-link mappings travel in beacons, so a forged beacon can take a link away from a client without ever sending a deauthentication. Keep beacon protection on, and log `NL80211_CMD_LINKS_REMOVED`. The `active_links` debugfs write used in step 6 is debug only and exists so a lab can drive link activation without a driver; never build a product on it.
:::

## Steps

Work in `start/`, then run your version in the VM as often as you like:

```sh
labs/common/lab-run.sh L11 start        # your version, then the check
labs/common/lab-run.sh L11              # the reference solution
labs/common/lab-run.sh L11 shell        # a shell in the VM, to explore
```

Results land in `build/labs/L11/`: `run.log` is the output of your script, `check.log` the verdict.

`start/run.sh` already builds an AP MLD with one link (2.4 GHz, channel 1), connects the station, saves `status.txt` and `mlo-status.txt`, reads `active_links` into `active-links.txt`, and pings over the connection into `ping.txt`. Three TODO items complete it.

1. **Add the second link (TODO 1).** `ap_link "$OUT/ap-link1.conf" a 36` writes a second configuration file for the 5 GHz band, channel 36. Pass both files to hostapd on one command line; `mld_ap=1` makes each BSS a link of the same MLD. The `lab_wait` already in the script waits for both channels to appear.
2. **Confirm two links.** After the station connects, `mlo-status.txt` (from `wpa_cli mlo_status`) must list two `link_id=` entries, and the two links must be on two frequencies. Save `iw dev wlan1 link` to `$OUT/iw-link.txt`: the check reads the `freq:` lines there and wants at least two distinct values.
3. **Confirm two active links.** `active-links.txt` holds the `active_links` bitmask. With both links up it reads `0x3`: bit 0 and bit 1, two links the driver is using. The reference waits for `0x3` before it saves the file.
4. **Per-link statistics (TODO 2).** Run `python3 "$LAB/mlo-stats.py" wlan1 > "$OUT/links.tsv"`. The script sends `NL80211_CMD_GET_STATION` as a dump with the request flag `NL80211_ATTR_STA_DUMP_LINK_STATS`, new in 7.3, and prints one tab-separated line per link: `station`, `link`, `link_addr`, then `rx_bytes`, `rx_packets`, `tx_bytes`, `tx_packets`, `tx_failed`, `signal_dbm`. Without the flag, the kernel returns only the MLD totals, which is what plain `iw` prints.
5. **No loss.** `ping.txt` must show ` 0% packet loss`. The 200-packet ping is already in the script.
6. **Force one link, then both (TODO 3).** Write `0x1` to the `active_links` file, send traffic, read the counters, then restore `0x3`. This is how you tell a link that carried frames from one that was merely negotiated. See the next section.

The check reads, under `$OUT`: `status.txt`, `mlo-status.txt`, `iw-link.txt`, `active-links.txt`, `links.tsv`, and `ping.txt`.

## What the counters say

The check counts received frames per link, column 5 (`rx_packets`) of `links.tsv`, and wants more than 100 on at least two links. It does not look at the transmit columns. Here is why, on `mac80211_hwsim`.

Which link transmits a given frame is the driver's decision, not the traffic's. `mac80211_hwsim_select_tx_link()` picks the next active link in round robin; you cannot make a particular link carry a flow by sending differently, you can only enable or disable links. So a transmit count tells you how the driver spread frames, not that a link was truly up.

The transmit path also attributes frames through state that belongs to the MLD, not the link. The pairwise key, the sequence numbers, and the txq queues are per connection (Module 12): a frame is queued for a station and a TID, then a link is chosen at the edge of the driver. A transmit counter can therefore be charged in a way that does not match the link that put the frame on the air.

A received frame is different. It was demodulated on one link and counted there. On hwsim, the AP MLD also round-robins its downlink across both active links, so with both links up the station's `rx_packets` grows on link 0 and link 1 together. That is the ground truth that both links carried frames. An association with two links, or two active links in the bitmask, proves only that the links were set up; the received counts prove they worked.

Step 6 makes the point directly. With `active_links` forced to `0x1`, only link 0 carries traffic: its `rx_packets` keeps growing while link 1 stops. Restore `0x3` and both move again. Write down, before you run, which counter you expect to change.

## Expected result

`status.txt` (excerpt):

```text
wpa_state=COMPLETED
key_mgmt=SAE-EXT-KEY
ap_mld_addr=02:00:00:00:00:00
```

`mlo-status.txt`, two links on two bands:

```text
link_id=0
freq=2412
...
link_id=1
freq=5180
```

`active-links.txt`:

```text
0x3
```

`links.tsv`, received frames growing on both links (your addresses and counts will differ):

```text
station	link	link_addr	rx_bytes	rx_packets	tx_bytes	tx_packets	tx_failed	signal_dbm
02:00:00:00:00:00	0	40:00:00:00:00:00	184320	152	118800	98	0	-30
02:00:00:00:00:00	1	42:00:00:00:00:00	168000	140	126000	102	0	-34
```

`ping.txt`:

```text
200 packets transmitted, 200 received, 0% packet loss, time 4231ms
```

The exact answers are in `trainer.md`.

## Cleanup

Nothing to undo: the virtual machine disappears with its radios. Delete `build/labs/L11` if you want.

## Going further

- Read `iw dev wlan1 station dump` next to `links.tsv`. `iw` prints MLD totals because it does not set the per-link flag; `mlo-stats.py` splits them. Confirm the totals equal the sum of the links.
- Capture on `hwsim0` (link addresses) and on `wlan1` (MLD addresses). A filter with the wrong address family gives an empty capture that looks like a radio fault.
- Force `0x2` instead of `0x1` and repeat step 6. Does the connection survive on link 1 alone, and does `rx_packets` move only there?
- Turn beacon protection off on one link only and watch for a forged-beacon link removal. An audit must check every link, not just the association link.

::: older
The per-link dump flag `NL80211_ATTR_STA_DUMP_LINK_STATS` is new in 7.3; before it, a dump returned only MLD totals and a monitor could not see a dying second link. `dormant_links` dates from 6.5 and `suspended_links` from 6.9, so code that must build on 6.1 cannot assume them. In 6.1 only `mac80211_hwsim` sets `WIPHY_FLAG_SUPPORTS_MLO`.
:::
