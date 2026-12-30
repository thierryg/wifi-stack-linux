# L08. Follow a packet through transmit

**Goal.** Prove with a function trace which transmit route a packet takes, then turn the fast path off and see the normal path take over.

**Duration.** 35 minutes. **Module.** 8.

## Needs

- Docker and the `wifi-course/lab:7.3` image
- Diagram D18 (transmit path) of Module 8

## Steps

Work in `start/`, then run your version in the VM as often as you like:

```sh
labs/common/lab-run.sh L08 start        # your version, then the check
labs/common/lab-run.sh L08              # the reference solution
labs/common/lab-run.sh L08 shell        # a shell in the VM, to explore
```

Results land in `build/labs/L08/`: `run.log` is the output of your script, `check.log` the verdict.

`setup.sh` connects a station (`wlan1` in namespace `sta`) to an access point (`wlan0` in namespace `ap`). `send NS ADDRESS COUNT` sends UDP datagrams of 1000 bytes in one direction, with no answer, so that the counts belong to one sender.

1. **Find the functions.** The fast path is `ieee80211_xmit_fast()`, the normal path goes through `ieee80211_build_hdr()`. Search for both in `/sys/kernel/tracing/available_filter_functions`. One of them is missing: the compiler inlined it into its only caller. Read `net/mac80211/tx.c` and find a function to trace instead.
2. **Count.** In `count()`, trace both with `trace-cmd start -p function -l FUNCTION -l FUNCTION`, send, stop, and save `trace-cmd show` to `$OUT/CASE.trace`. Write the two counts to `counts.tsv`.
3. **Disable the fast path.** `ieee80211_check_fast_xmit()` refuses any station while a fragmentation threshold is set. Run `iw phy phy0 set frag 512` in namespace `ap`, and count again. Remove the threshold with `frag off`.
4. **Other direction.** Send from `sta` to `ap` with default settings. Predict the result first.
5. **Call trees.** Use the `function_graph` tracer with `-g ieee80211_subif_start_xmit --max-graph-depth 4` and a single datagram. Save one tree for each route: `$OUT/ap-default.graph` and `$OUT/ap-frag.graph`.

## Expected result

100 datagrams per case (`build/labs/L08/counts.tsv`):

```text
case	fast	normal
ap-default	100	0
ap-frag	0	100
ap-restored	100	0
sta-default	0	100
```

The fast path:

```text
 0)               |  ieee80211_subif_start_xmit [mac80211]() {
 0)               |    __ieee80211_subif_start_xmit [mac80211]() {
 0)   1.305 us    |      __rcu_read_lock();
 0)               |      ieee80211_lookup_ra_sta [mac80211]() {
 0)   1.835 us    |        sta_info_get [mac80211]();
 0)   2.828 us    |      }
 0)               |      ieee80211_select_queue [mac80211]() {
 0)   3.313 us    |        __skb_get_hash_net();
 0)   0.440 us    |        cfg80211_classify8021d [cfg80211]();
 0)   0.425 us    |        ieee80211_downgrade_queue [mac80211]();
 0)   6.255 us    |      }
 0)   0.967 us    |      ieee80211_aggr_check [mac80211]();
 0)   0.410 us    |      ieee80211_tx_skb_fixup [mac80211]();
 0)               |      __ieee80211_xmit_fast [mac80211]() {
 0)   0.291 us    |        ieee80211_skb_resize [mac80211]();
 0)   0.298 us    |        skb_push();
 0) ! 191.630 us  |        ieee80211_queue_skb [mac80211]();
 0) ! 194.551 us  |      }
 0)   0.317 us    |      __rcu_read_unlock();
 0) ! 212.696 us  |    }
 0) ! 215.219 us  |  }
```

The normal path, for the same datagram size:

```text
 1)               |  ieee80211_subif_start_xmit [mac80211]() {
 1)               |    __ieee80211_subif_start_xmit [mac80211]() {
 1)   1.489 us    |      __rcu_read_lock();
 1)               |      ieee80211_lookup_ra_sta [mac80211]() {
 1)   1.635 us    |        sta_info_get [mac80211]();
 1)   2.665 us    |      }
 1)               |      ieee80211_select_queue [mac80211]() {
 1)   3.220 us    |        __skb_get_hash_net();
 1)   0.377 us    |        cfg80211_classify8021d [cfg80211]();
 1)   0.385 us    |        ieee80211_downgrade_queue [mac80211]();
 1)   5.870 us    |      }
 1)   0.852 us    |      ieee80211_aggr_check [mac80211]();
 1)   0.337 us    |      ieee80211_tx_skb_fixup [mac80211]();
 1)               |      ieee80211_build_hdr [mac80211]() {
 1)   0.296 us    |        ieee80211_ap_tx_addr_get [mac80211]();
 1)   0.273 us    |        skb_pull();
 1)   0.273 us    |        skb_push();
 1)   0.254 us    |        skb_push();
 1)   0.253 us    |        skb_push();
 1)   4.780 us    |      }
 1)               |      ieee80211_xmit [mac80211]() {
 1)   0.376 us    |        ieee80211_skb_resize [mac80211]();
 1)   0.352 us    |        ieee80211_set_qos_hdr [mac80211]();
 1) ! 207.986 us  |        ieee80211_tx [mac80211]();
 1) ! 210.521 us  |      }
 1)   0.396 us    |      __rcu_read_unlock();
 1) ! 232.432 us  |    }
 1) ! 235.260 us  |  }
```

Function names and inlining depend on the compiler and the configuration: tracing is *debug only*.

## Cleanup

Nothing to undo: the virtual machine disappears with its radios. Delete `build/labs/L08` if you want.

## Going further

- Why does the station use the normal path? Read the first test of `ieee80211_check_fast_xmit()` that mentions power save, then `/sys/kernel/debug/ieee80211/phy1/hwflags`.
- With the threshold set, is each datagram really sent in fragments? Capture on `hwsim0` and look at the *More Fragments* bit. Explain what you see with the Block Ack session in mind.
- Repeat the measurement with TCP. When does the fast path decline a frame?
