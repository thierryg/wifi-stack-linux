# L15. Trainer notes

## Timing

| Minutes | Activity |
|---|---|
| 0-5 | Run `start`, read the failures together |
| 5-20 | TODO 1, the longest gap: elements, units, reference |
| 20-30 | TODO 2 |
| 30-35 | TODO 3 |
| 35-45 | Unload at bad moments, builds for 6.1 and 7.4, discussion |

A run takes one to three minutes, mostly for boot and module build. Ask participants to open `lab-run.sh L15 shell` once and rebuild inside, by editing in the VM, if their computer is slow.

## Usual failures

- **The BSS appears with signal -0.42 dBm.** The value was given in dBm. `.signal` is in mBm: use `DBM_TO_MBM()`.
- **The scan is empty after TODO 1.** A length byte in the elements is wrong, or the function still returns `NULL`.
- **Connected, but no packet is sent.** `netif_carrier_on()` is missing.
- **`WARNING` in cfg80211 at the second connection, or a refcount report.** `cfg80211_put_bss()` was called after `cfg80211_connect_bss()`, which already took the reference.
- **`station dump` shows no signal.** The bit in `sinfo->filled` is missing.
- **"the VM produced no check".** The time limit was reached: set `LAB_TIMEOUT=900`.

## Answers

- *Who completed the scan when the interface went down?* `toyfmac_stop()`, as aborted. `iw` reports that the scan was aborted. The work was cancelled before it ran.
- *Why `xchg()` and not a flag?* The test and the clear must be one operation. With a separate test, the work and the abort could both see the request.
- *Why does `cancel_delayed_work_sync()` not deadlock under the wiphy mutex?* Because the work does not take that mutex.
- *What changes with `wiphy_delayed_work`?* The work runs under the wiphy mutex, like `.scan` and `.abort_scan`, so they exclude each other. `.ndo_stop` does not run under that mutex by itself: take it with `wiphy_lock()` before the cancel. Afterwards a plain pointer is enough.
- *Can the driver roam?* Yes: `cfg80211_roamed()` reports a decision that the device already took. It needs a second BSS entry.

Solution: `solution/toyfmac.c`.
