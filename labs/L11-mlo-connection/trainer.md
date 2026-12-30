# L11 trainer notes

**Timing.** 5 minutes for the second link and the association, 10 to confirm two active links and read the per-link statistics, 10 for the forced-link comparison in step 6, 10 for the discussion of what the counters prove.

One run takes a little over a minute in the VM on a host with KVM.

## Answers

The three TODO items, as the solution writes them:

- **TODO 1.** Add the second link and give both files to hostapd:

  ```sh
  ap_link "$OUT/ap-link1.conf" a 36
  ip netns exec ap hostapd -B -f "$OUT/hostapd.log" "$OUT/ap-link0.conf" "$OUT/ap-link1.conf"
  ```

  and change the `lab_wait` to expect two channels, not one.
- **TODO 2.** `python3 "$LAB/mlo-stats.py" wlan1 > "$OUT/links.tsv"`, after saving `iw dev wlan1 link` to `$OUT/iw-link.txt`.
- **TODO 3.** Force one link, run traffic, read the counters, restore both:

  ```sh
  links=/sys/kernel/debug/ieee80211/phy1/netdev:wlan1/active_links
  echo 0x1 > "$links"
  ping -i 0.02 -c 100 -q 10.11.0.1
  python3 "$LAB/mlo-stats.py" wlan1          # link 0 moved, link 1 did not
  echo 0x3 > "$links"
  ```

Keyed to `check.sh`, five criteria:

| Criterion | What satisfies it |
|---|---|
| station connected with SAE-EXT-KEY to an AP MLD | `status.txt` has `wpa_state=COMPLETED`, `key_mgmt=SAE-EXT-KEY`, and `ap_mld_addr=` |
| two links on two frequencies | two `link_id=` lines in `mlo-status.txt`, and at least two distinct `freq:` values in `iw-link.txt` |
| two links active in mac80211 | `active-links.txt` is a bitmask with at least two bits set, `0x3` |
| per-link frames received on both links | `links.tsv` column 5 (`rx_packets`) above 100 on at least two distinct links |
| no packet lost | `ping.txt` contains ` 0% packet loss` |

The fourth criterion counts `rx_packets`, not `tx_packets`; the reason is the README section "What the counters say". In short: on hwsim the transmit link is chosen by the driver round robin and attributed through per-MLD state, so a received count is the only reliable proof that a link carried frames.

## Usual failures

| Symptom | Cause |
|---|---|
| Only one `link_id` in `mlo-status.txt` | The second `ap_link` file was not created, or hostapd got only one file on its command line |
| "two links on two frequencies" fails despite two links | `iw-link.txt` was not saved; `start/run.sh` prints `iw dev wlan1 link` but does not write the file |
| `active-links.txt` reads `0x1` | The second link is valid but not active yet; the reference waits for `0x3` with `lab_wait` before reading the file |
| `links.tsv` has only MLD totals, one line | `mlo-stats.py` was not used, or plain `iw` output was redirected instead; the per-link flag is what splits the links |
| `rx_packets` large on one link, near zero on the other | A link never became active, or traffic ran while `active_links` was still forced to `0x1` from step 6; restore `0x3` before the final `mlo-stats.py` |
| Station stuck in `SCANNING` | `sae_pwe` mismatch, or the daemons were built without `CONFIG_IEEE80211BE`; the lab image has it |

## Going further

- **MLD totals.** `iw dev wlan1 station dump` prints combined counters because it does not set `NL80211_ATTR_STA_DUMP_LINK_STATS`. The per-link `rx_packets` and `tx_packets` sum to the totals; signal cannot be summed, so the MLD report shows the best link and a dying second link stays hidden.
- **Captures.** `hwsim0` carries link addresses, `wlan1` carries MLD addresses. The wrong filter yields an empty capture that looks like a radio problem, not a filter mistake.
- **`0x2` alone.** The connection survives on link 1 by itself, and only link 1's `rx_packets` moves. This shows the activation set, not the link ID, decides which radio carries traffic.
- **Per-link beacon protection.** An AP MLD has one beacon, one group key, and one regulatory situation per link. A setting changed on one link only, such as `beacon_prot`, leaves the others exposed. Audit each link.

`start/run.sh` passes two of the five criteria: the SAE-EXT-KEY association to the AP MLD, and the no-loss ping over the single link. The other three need the second link, the two active links, and the per-link statistics.
