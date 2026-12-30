# L05 trainer notes

**Timing.** 5 minutes to explore at the prompt, 20 to write the three loops, 5 to discuss locking. Start the first run early: loading the symbols is slow.

## Usual failures

- **`provided file ... did not match any loaded modules`.** drgn identifies loaded modules with the help of `vmlinux`: pass both. `drgn.sh` does.
- **Garbage after the cast.** `cast()` on `wiphy` instead of `wiphy.priv`, or a missing `*` in the type name.
- **`address_of_()` forgotten.** `list_for_each_entry()` expects a pointer to the list head.
- **All stations under every interface.** `sta_list` is per device. Filter on `sta.sdata`.
- **RCU pointers.** `ptk[]` and `fast_tx` are `__rcu`. drgn reads the raw pointer, which is what we want here. It may be NULL.

## Answers

- **Who protects these lists?** Writers hold the wiphy mutex, and readers may use RCU. drgn does neither: it reads while the kernel runs, so a list may change under it and a pointer may refer to freed memory. drgn then prints nonsense or raises `FaultError`, but the kernel is not affected.
- **Crash dump.** The dump is frozen, so all structures are consistent with each other.
- **P2P-Device entries.** wpa_supplicant creates one for each radio that supports it. It has a `sub_if_data` but no netdev.
- **`fast_tx=no` on stations.** `ieee80211_check_fast_xmit()` gives up for a station interface when the hardware sets `SUPPORTS_PS` without `SUPPORTS_DYNAMIC_PS`, as `mac80211_hwsim` does without MLO.

`start/` prints the wiphys only and passes one criterion of eight. The last criterion compares the tree with `iw dev ... station dump`, taken just before the drgn run.
