# L14 trainer notes

**Timing.** 5 minutes for the medium and the peer links, 10 to warm up the metric and confirm the two-hop path, 10 for the removal, the ping, and the discussion.

## Answers

Keyed to the five criteria in `check.sh`.

1. **n1 has two established peers.** `l14_nodes` joins all three to `lab-mesh` on 2437 MHz. Peering runs the `plink` state machine; `lab_wait` blocks until n1 shows two `plink: ESTAB` lines. The check counts `plink:.*ESTAB` in `peers-n1.txt` and wants exactly two.
2. **Before the removal, the path goes through n2.** The weak 4 dB direct link (TODO 1, `l14_medium 4`) gives the n1-n3 link a near-worst airtime metric, while n1-n2 and n2-n3 at 40 dB are cheap. HWMP's PREQ/PREP exchange builds a path to n3 whose next hop is n2. The check wants at least ten samples before `removed-at` where the next hop equals `n2`.
3. **n2 forwarded unicast frames.** `ieee80211_rx_mesh_data()` on n2 decrements the TTL and forwards each data frame between the ends; `mesh_stats/fwded_unicast` counts them. With 200-sample warm-up pings plus the measurement ping, the count is well over 50. The check reads `n2-forwarded.txt` and wants `>= 50`.
4. **After the removal, the path is direct.** `date +%s.%N` into `removed-at.txt`, then `ip link set mesh0 down` on n2. The link break triggers a PERR that removes the stale path; HWMP rediscovers n3 directly (the only remaining link). The check skips a 6 s settling window, then wants at least ten samples with next hop `n3` and none with next hop `n2`.
5. **The ping survives.** The reference runs `ping -D -i 0.1 -c 350` through the whole scenario. The `-D` timestamps let the check count replies after `removed-at + 6 s`; it wants at least twenty, which proves connectivity was restored, not merely that the path table changed.

`check.sh` reads the recorded files directly (MACs from `nodes.txt`, the removal time from `removed-at.txt`), so the criteria are structural, not digests. `start/` passes zero of five until both TODO items are done: without `l14_medium` the direct link is as good as the relay and the path never goes through n2, and without the removal block `removed-at.txt`, `n2-forwarded.txt`, and the post-removal samples are missing.

## The metric warm-up

The subtle point is step 3 of the README. A mesh link that has carried no unicast data has a pessimistic default metric, so a fresh mesh may pick the direct link even when it is weak. The reference pings each pair (n1-n2, n3-n2, n1-n3) a few hundred times before the measurement, which lets rate control and the airtime estimate settle. Only then is the two-hop path reliably cheaper than the 4 dB direct link. Skipping the warm-up is the most common reason the "before" path is not n2.

## Usual failures

- **Path is direct from the start.** `l14_medium` not called, or called after `l14_nodes`. Start the medium first, with a weak n1-n3 SNR (4 dB).
- **Metric favors the direct link anyway.** Warm-up pings skipped; the two-hop links still carry their default metric. Run the three warm-up pings before the measurement.
- **Fewer than 50 forwarded frames.** The counter was read from the wrong node or the wrong phy. n2 is `phy1` (`netdev:mesh0`); read it just before taking n2 down, not after.
- **n2 still appears as next hop after removal.** The 6 s window was not respected, or the path had not expired. HWMP needs a PERR and a rediscovery; the check already allows 6 s of slack.
- **Too few pings after the change.** The ping count was too low, or the run ended before connectivity returned. Use a long count (`-c 350`) so traffic spans both halves.
- **`removed-at.txt` has the wrong clock.** Use `date +%s.%N`; the samples in `next-hop.tsv` are stamped the same way by `watch_next_hop`.

## Going further

- **PERR on removal.** `iw dev mesh0 mpath dump` right after n2 goes down shows the path to n3 flagged for deletion, then rebuilt. The 10-frame hold queue (`dot11MeshHWMPmaxPREQretries` governs the retries) explains the one- to two-second silence.
- **Raise the SNR.** `l14_medium 30` makes the direct link cheap enough that HWMP never routes through n2; the removal then changes nothing. The topology is unchanged — only the link quality decides.
- **batman-adv.** With `mesh_fwding=0`, forwarding moves above mesh0 and `iw mpath dump` is empty; batman-adv maintains its own routes and works over Ethernet too.
- **The metric formula.** `airtime_link_metric_get()` estimates the airtime for an 8192-bit test frame from the rate and the failure average; a link above 95% failure gets the worst metric. This is why a weak direct link loses to two good hops.
