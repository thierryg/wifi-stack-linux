# L14. Build a three-node mesh

**Goal.** Join three nodes into an 802.11s mesh where the middle node relays for the ends, watch HWMP pick the two-hop path, then remove the middle node and watch the path become direct, all without losing the ping.

**Duration.** 25 minutes. **Module.** 15.

## Needs

- Docker and the `wifi-course/lab:7.3` image
- Three `mac80211_hwsim` radios and `wmediumd` (the simulated medium)
- `iw`, `ping`, and `ip netns` from the lab image
- `net/mac80211/mesh_hwmp.c` and `mesh_pathtbl.c` of Linux 7.3

## Steps

Work in `start/`, then run your version in the VM as often as you like:

```sh
labs/common/lab-run.sh L14 start        # your version, then the check
labs/common/lab-run.sh L14              # the reference solution
labs/common/lab-run.sh L14 shell        # a shell in the VM, to explore
```

Results land in `build/labs/L14/`: `run.log` is the output of your script, `check.log` the verdict.

`testbed.sh` gives you three helpers. `l14_medium SNR` starts `wmediumd` with a strong link (40 dB) between n1-n2 and n2-n3, and a link of `SNR` dB between n1 and n3. `l14_nodes` moves each radio into its own namespace (`n1`, `n2`, `n3`), renames it `mesh0`, and addresses it `10.14.0.N`. `watch_next_hop SAMPLES` samples the next hop from n1 to n3 four times per second into `$OUT/next-hop.tsv`. Two TODO items are yours.

1. **A weak direct link (TODO 1).** Call `l14_medium 4` before `l14_nodes`. Without a simulated medium every node hears every other node equally well, HWMP picks the direct one-hop path from the start, and nothing changes when you remove n2. A direct link of about 4 dB SNR is too poor to carry data, so the airtime metric makes n1 reach n3 through n2 instead.
2. **The nodes join.** The start script already joins all three to `lab-mesh` on 2437 MHz and waits until n1 has two peers in `plink: ESTAB`. It saves `iw dev mesh0 station dump` of n1 to `$OUT/peers-n1.txt`.
3. **Warm up the metric (reference does this).** HWMP's airtime metric is a pessimistic default on a link that has carried no unicast frame. Send a few hundred pings between each pair first, so each link's rate control has real data and the metric reflects it. Then dump the path again; n1 should reach n3 with next hop n2.
4. **Traffic, then remove n2 (TODO 2).** Start a long `ping -D` from n1 to n3 (keep `-D` so each line carries a timestamp). While it runs and `watch_next_hop` samples the path, record:
   - `$OUT/removed-at.txt` from `date +%s.%N`, the instant just before you take n2 down,
   - `$OUT/n2-forwarded.txt` from n2's `fwded_unicast` counter in debugfs (`/sys/kernel/debug/ieee80211/phy1/netdev:mesh0/mesh_stats/fwded_unicast`),
   then bring n2's `mesh0` down (`ip link set mesh0 down`) and keep watching the next hop for another half minute.
5. **Write the identities.** Save `$OUT/nodes.txt` with `n1=`, `n2=`, and `n3=` set to each node's MAC address (the testbed exports `mac1`, `mac2`, `mac3`).

The check then confirms: n1 had two peers; before the removal the path to n3 went through n2 for at least ten samples; n2 forwarded at least 50 unicast frames; from 6 seconds after the removal n2 is never the next hop and the path is direct; and the ping kept flowing after the change (at least 20 replies past `removed-at + 6 s`).

## Expected result

An excerpt from the reference run:

```text
## 1. Medium and nodes
Station 42:00:00:00:01:00 (on mesh0)
	mesh plink:	ESTAB
	mesh airtime link metric: 254
Station 42:00:00:00:02:00 (on mesh0)
	mesh plink:	ESTAB
	mesh airtime link metric: 10921
# timeline, one line per change: time, next hop, metric
1700000012.ymmm	42:00:00:00:01:00	289
1700000029.xnnn	42:00:00:00:02:00	254
# samples per next hop, before and after the removal
before 42:00:00:00:01:00 128
after 42:00:00:00:02:00 110
```

The two-hop metric to n3 (through n2, about 254 + 254) beats the weak direct link (about 10921) before the removal; afterwards only the direct link remains and HWMP uses it. The mesh path dumps:

```text
# mpath-before.txt
DEST ADDR         NEXT HOP          ... METRIC  ... FLAGS
42:00:00:00:02:00 42:00:00:00:01:00 ... 254     ... 0x5
# mpath-after.txt
42:00:00:00:02:00 42:00:00:00:02:00 ... 10921   ... 0x5
```

`n2-forwarded.txt` holds a count well above 50, and the ping's longest silence is a second or two. The answers are in `trainer.md`.

## Cleanup

Nothing to undo: the virtual machine disappears with its radios and namespaces. Delete `build/labs/L14` if you want.

## Going further

- Dump `iw dev mesh0 mpath dump` on n1 the moment n2 goes down. You should see a path error (PERR) remove the stale path before the new one is discovered; the hold queue (10 frames) explains the brief silence.
- Raise the n1-n3 SNR with `l14_medium 30`. At some point the direct link's metric beats the two-hop path and n2 never forwards: the topology has not changed, only the physics.
- Set `mesh_fwding=0` and run `batman-adv` on top. Path selection then happens above mesh0, and `iw mpath dump` no longer shows the relay.
- Read `airtime_link_metric_get()`: the metric is the estimated airtime for an 8192-bit test frame, so a slower or lossier link costs more even at one hop.

::: older
The mesh data path, HWMP, and the airtime metric are stable between 6.1 and 7.3; the debugfs path to `fwded_unicast` and the exact column order of `iw mpath dump` can shift with the `iw` and kernel versions. Confirm the counter path on your own kernel with `find /sys/kernel/debug/ieee80211 -name fwded_unicast`.
:::
