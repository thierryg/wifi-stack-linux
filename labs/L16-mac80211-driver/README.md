# L16. Write a minimal mac80211 driver

**Goal:** complete `toysmac`, a SoftMAC driver with two virtual radios, so that they associate with WPA2 and exchange a ping.

**Duration:** 45 minutes. **Needs:** the lab image; no radio. **Module:** 17. Do Lab L15 first.

## What you get

| File | Role |
|---|---|
| `start/toysmac.c` | The driver with four gaps marked `TODO`. It already compiles and loads. |
| `start/toysmac_trace.h` | The trace event `toysmac:toysmac_air`, complete. |
| `solution/` | The complete driver. |
| `build.sh`, `scenario.sh`, `check.sh` | Build, exercise, verify. |

The "air" is `toysmac_air()`: it copies a frame to the other radio when both are on the same channel. mac80211 does the rest, including encryption.

```text
namespace ap                      namespace sta
hostapd                           wpa_supplicant
ap0  10.16.0.1                    sta0  10.16.0.2
toysmac0  ---- toysmac_air() ---- toysmac1
```

The namespaces are necessary. In a single one, both addresses would be local, and the ping would go through the loopback interface.

## Steps

1. Run the unmodified driver. The access point starts, but it is silent:

   ```sh
   labs/common/lab-run.sh L16 start
   ```

2. **TODO 4 and 3**, the beacon timer, then the beacon. Run again: `build/labs/L16/air.txt` contains frames with `fc=0x0080`, one every 102.4 ms.

3. **TODO 1**, `toysmac_receive()`: hand a copy of each frame to mac80211. The station now sees the access point.

4. **TODO 2**, `toysmac_tx()`: report the TX status. Compare `station.txt` before and after.

5. Build for the other kernels:

   ```sh
   tar cf - labs/L16-mac80211-driver | docker run --rm -i wifi-course/lab:7.3 \
       sh -c 'tar xf - -C /work && labs/L16-mac80211-driver/build.sh start all'
   ```

6. Look for the version checks in the source. For each, say what would happen without it.

On a loaded computer, set `LAB_TIMEOUT=900`.

## Expected result

`labs/common/lab-run.sh L16 solution` reports 10 criteria out of 10. From `run.log`:

```console
$ ip netns exec sta wpa_cli -i sta0 status
bssid=02:00:00:16:00:01
[...]
pairwise_cipher=CCMP
group_cipher=CCMP
key_mgmt=WPA2-PSK
[...]
wpa_state=COMPLETED
$ ip netns exec sta ping -c 10 -i 0.2 -W 1 10.16.0.1
[...]
10 packets transmitted, 10 received, 0% packet loss, time 1838ms
$ ip netns exec ap iw dev ap0 station dump
Station 02:00:00:16:00:02 (on ap0)
[...]
	tx packets:	15
	tx retries:	0
	tx failed:	0
[...]
	MFP:		yes
```

The scenario then unloads the module, first after a clean shutdown, then three times during a flood ping. The kernel log must stay free of KASAN, lockdep, and `WARNING` reports.

## Cleanup

Nothing to do: the VM and its container are removed at the end. Delete `build/labs/L16/` if you no longer need the results.

## Going further

- Lose one frame out of five in `toysmac_air()`. Watch the rate that minstrel_ht selects, and `tx failed`.
- Add `.set_key` returning `-EOPNOTSUPP`, then `0`. Explain the second result with `air.txt`.
- Replace the helper in `.wake_tx_queue` by your own loop with `ieee80211_next_txq()` and `ieee80211_tx_dequeue()`.
- Add `.sta_state` with a trace event, and compare the sequence with Module 6.
