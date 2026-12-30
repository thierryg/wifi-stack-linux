# H. bpftrace and drgn scripts

They need BTF (`CONFIG_DEBUG_INFO_BTF`) or DWARF. The course kernel has both. All of them read only; none changes the state of the system. Function and tracepoint names: Linux 7.3.

## Station state transitions

```sh
# old and new state are the enum values of ieee80211_sta_state (0 to 4)
bpftrace -e 'tracepoint:mac80211:drv_sta_state {
    printf("%s %d -> %d\n", strftime("%H:%M:%S.%f", nsecs), args->old_state, args->new_state); }'
```

## Time spent in the driver to install a key

```sh
bpftrace -e '
kprobe:drv_set_key { @t[tid] = nsecs; }
kretprobe:drv_set_key /@t[tid]/ {
    printf("set_key: %d us, returned %d\n", (nsecs - @t[tid]) / 1000, (int32)retval);
    delete(@t[tid]); }'
```

`drv_set_key()` is not inlined in 7.3 (`net/mac80211/driver-ops.c`). Many other `drv_*` wrappers are static inline functions, which a kprobe cannot reach: use the `mac80211:drv_*` tracepoints for them.

## Which route do transmitted frames take?

```sh
bpftrace -e '
kprobe:__ieee80211_xmit_fast { @fast = count(); }
kprobe:ieee80211_subif_start_xmit_8023 { @encap_offload = count(); }
kprobe:ieee80211_subif_start_xmit { @all_80211 = count(); }
interval:s:5 { print(@fast); print(@encap_offload); print(@all_80211); clear(@fast); clear(@encap_offload); clear(@all_80211); }'
```

The gap between `@all_80211` and `@fast` is the traffic of the normal path.

## Packets dropped, with reason and location

```sh
bpftrace -e 'tracepoint:skb:kfree_skb {
    @[args->reason, ksym(args->location)] = count(); }'
```

mac80211 has its own drop reasons in a separate subsystem range, defined in `net/mac80211/drop.h` (Module 9).

## Disconnection, with the call stack that decided it

```sh
bpftrace -e 'kprobe:ieee80211_set_disassoc { printf("%s\n%s\n", comm, kstack(12)); }'
```

## Walk the devices and stations with drgn

```python
#!/usr/bin/env drgn
# SPDX-License-Identifier: BSD-3-Clause
# wiphy -> interface -> station, from the running kernel. Run as root.
from drgn import Object
from drgn.helpers.linux.list import list_for_each_entry

for rdev in list_for_each_entry("struct cfg80211_registered_device",
                                prog["cfg80211_rdev_list"].address_of_(), "list"):
    print(f"wiphy {rdev.wiphy_idx.value_()}")
    if rdev.ops.value_() != prog["mac80211_config_ops"].address_:
        print("  FullMAC driver: no mac80211 state")
        continue
    # wiphy_priv() of a mac80211 device is its struct ieee80211_local
    local = Object(prog, "struct ieee80211_local", address=rdev.wiphy.priv.address_)
    for sdata in list_for_each_entry("struct ieee80211_sub_if_data",
                                     local.interfaces.address_of_(), "list"):
        print(f"  {sdata.name.string_().decode()} type={sdata.vif.type.format_(type_name=False)}")
    for sta in list_for_each_entry("struct sta_info", local.sta_list.address_of_(), "list"):
        addr = ":".join(f"{b.value_():02x}" for b in sta.sta.addr)
        print(f"  station {addr} on {sta.sdata.name.string_().decode()}"
              f" state={sta.sta_state.format_(type_name=False)}")
```

Lab L05 develops this script step by step. Reading a live kernel without locks can show an object that is being changed: run it twice before you draw a conclusion.
