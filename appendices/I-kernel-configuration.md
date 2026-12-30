# I. Kernel configuration

Fragments to merge with `scripts/kconfig/merge_config.sh`. Symbol names: Linux 7.3. After the merge, check that each option survived `olddefconfig`, as `lab/config-check.sh` does: a missing dependency removes an option silently.

## Minimal product: one station, one driver

```text
CONFIG_WIRELESS=y
CONFIG_CFG80211=m
# CONFIG_CFG80211_WEXT is not set
# CONFIG_CFG80211_DEVELOPER_WARNINGS is not set
CONFIG_CFG80211_REQUIRE_SIGNED_REGDB=y
CONFIG_CFG80211_USE_KERNEL_REGDB_KEYS=y
CONFIG_MAC80211=m
# CONFIG_MAC80211_MESH is not set
# CONFIG_MAC80211_DEBUGFS is not set
CONFIG_WLAN=y
CONFIG_RFKILL=y
# then exactly one driver, for example:
CONFIG_BRCMFMAC=m
CONFIG_BRCMFMAC_SDIO=y
```

A FullMAC driver such as `brcmfmac` does not need `CONFIG_MAC80211` at all. Leave it out: it removes a large parser from the attack surface.

## Hardening on top

```text
CONFIG_MODULE_SIG=y
CONFIG_MODULE_SIG_FORCE=y
CONFIG_SECURITY_LOCKDOWN_LSM=y
CONFIG_IOMMU_DEFAULT_DMA_STRICT=y
CONFIG_INIT_ON_ALLOC_DEFAULT_ON=y
CONFIG_FORTIFY_SOURCE=y
CONFIG_HARDENED_USERCOPY=y
CONFIG_SLAB_FREELIST_HARDENED=y
CONFIG_SLAB_FREELIST_RANDOM=y
CONFIG_BUG_ON_DATA_CORRUPTION=y
# CONFIG_NL80211_TESTMODE is not set
# CONFIG_DEBUG_FS is not set
```

`CONFIG_NL80211_TESTMODE` is often needed by factory tools. Build a separate factory kernel rather than leaving it in the product.

## Debug

The course kernel uses [`labs/common/course.fragment`](../labs/common/course.fragment): BTF and DWARF, function and graph tracing, `PROVE_LOCKING`, `KASAN`, `DEBUG_ATOMIC_SLEEP`, and KUnit. On real hardware, expect timing to change: a race can vanish under KASAN, and throughput numbers mean nothing.

## Useful extras for a driver developer

| Option | Effect |
|---|---|
| `CONFIG_CFG80211_DEBUGFS` | Thresholds and queue state of cfg80211 |
| `CONFIG_MAC80211_DEBUG_COUNTERS` | More counters in `statistics/` |
| `CONFIG_MAC80211_MESSAGE_TRACING` | Messages in the trace, in order with other events |
| `CONFIG_CFG80211_CERTIFICATION_ONUS` | Unlocks options that make *you* responsible for compliance: never in a product by accident |
| `CONFIG_WANT_DEV_COREDUMP` | Firmware dumps through devcoredump |
