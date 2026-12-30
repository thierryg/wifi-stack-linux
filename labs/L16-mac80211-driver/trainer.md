# L16. Trainer notes

## Timing

| Minutes | Activity |
|---|---|
| 0-5 | Run `start`; read `toysmac_air()` together |
| 5-20 | TODO 4 and 3: beacons visible in the trace |
| 20-30 | TODO 1: receive, first association |
| 30-37 | TODO 2: TX status |
| 37-45 | Unload under traffic, version checks, discussion |

Module 17 presents these four functions, so participants can start from the slides. If time is short, give TODO 4 and keep the others.

## Usual failures

- **No beacon at all.** `beacon_interval` is not set, or the timer starts with a relative mode and an absolute time.
- **Beacon period of 100 ms.** The interval was converted as milliseconds. One time unit is 1024 microseconds.
- **Build failure on a 32-bit kernel, `__divdi3` or `__udivdi3`.** Use `div64_u64()`, not `/`.
- **"sleeping function called from invalid context".** `GFP_KERNEL` in `toysmac_receive()`, which holds a spinlock.
- **Beacons visible, no scan result.** The RX status was not copied, so the frequency is zero.
- **Memory grows.** The beacon was not freed. No TX status returns it.
- **Failure at unload only.** The timer was started again after `.stop`, or a participant changed the order in `toysmac_destroy()`.

## Answers

- *Why does the ping need namespaces?* Both addresses would be local; the kernel would use the loopback interface.
- *Why `ieee80211_rx_irqsafe()`?* A direct receive could answer at once, transmit, and enter `toysmac_air()` again while its lock is held: a deadlock on the same CPU.
- *Why is `pmf=1` in `wpa_cli status`, although the station requires protection?* The field shows what the access point advertises: 1 for capable, 2 for required. `MFP: yes` in the station dump shows the result of the negotiation.
- *What happens without the version checks?* `.stop` and `.config` have another prototype: the build fails. Without `.wake_tx_queue`, or without the emulation helpers, the driver builds, but `ieee80211_alloc_hw_nm()` returns `NULL` with a warning.
- *`.set_key` returning 0 without hardware crypto?* mac80211 believes that the device encrypts, and hands over frames in clear text with the Protected bit set. This is a real class of driver bug: the link may even work between two identical devices. Compare the content, not only the header.

Solution: `solution/toysmac.c`.
