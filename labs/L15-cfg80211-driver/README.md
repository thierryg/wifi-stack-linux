# L15. Write a minimal cfg80211 driver

**Goal:** complete `toyfmac`, a FullMAC driver without hardware, so that `iw` scans and connects to a fake access point.

**Duration:** 45 minutes. **Needs:** the lab image; no radio. **Module:** 17.

## What you get

| File | Role |
|---|---|
| `start/toyfmac.c` | The driver with three gaps marked `TODO`. It already compiles and loads. |
| `solution/toyfmac.c` | The complete driver. |
| `build.sh` | Builds a variant for one or several kernels, with `W=1`. |
| `scenario.sh` | Loads the driver, scans, connects, and unloads at bad moments. |
| `check.sh` | Reads the results of the scenario. |

The driver registers a wiphy with one band and one interface, `toy0`. Two delayed works play the firmware: one ends a scan, the other ends a connection.

## Steps

Run every command from the root of the repository.

1. Run the unmodified driver and read what is missing:

   ```sh
   labs/common/lab-run.sh L15 start
   ```

   The scan is empty and the connection times out. That is the expected starting point.

2. **TODO 1**, `toyfmac_inform_bss()`: report the access point to cfg80211. Run again. `iw dev toy0 scan` now lists `toy-ap`.

3. **TODO 2**, `toyfmac_connect_work()`: report a successful connection and turn the carrier on. Think about who owns the BSS reference afterwards.

4. **TODO 3**, `toyfmac_fill_station()`: report signal, packets, bytes, and rate.

5. Build for the oldest and newest kernels of the course:

   ```sh
   tar cf - labs/L15-cfg80211-driver | docker run --rm -i wifi-course/lab:7.3 \
       sh -c 'tar xf - -C /work && labs/L15-cfg80211-driver/build.sh start all'
   ```

6. To explore by hand, open a VM with `labs/common/lab-run.sh L15 shell`, then:

   ```sh
   $LAB/build.sh start && modprobe cfg80211
   insmod /tmp/toy-build/1/toyfmac.ko scan_ms=5000
   ip link set toy0 up
   iw dev toy0 scan & sleep 1; ip link set toy0 down
   ```

   What does `iw` print, and which of the three callers completed the scan?

On a loaded computer, the VM needs more than the default 300 seconds: set `LAB_TIMEOUT=900`.

## Expected result

With all gaps filled, or with `labs/common/lab-run.sh L15 solution`, `check.sh` reports 10 criteria out of 10. The results are in `build/labs/L15/`. From `run.log`:

```console
$ iw dev toy0 scan
BSS 02:00:00:15:00:01(on toy0)
[...]
	freq: 2437.0
	beacon interval: 100 TUs
	capability: ESS (0x0001)
	signal: -42.00 dBm
[...]
	SSID: toy-ap
	Supported rates: 1.0* 2.0* 5.5* 11.0*
	DS Parameter set: channel 6
$ iw dev toy0 link
Connected to 02:00:00:15:00:01 (on toy0)
	SSID: toy-ap
	freq: 2437.0
	TX: 810 bytes (9 packets)
	signal: -42 dBm
	tx bitrate: 54.0 MBit/s
```

The driver never receives: a ping gets no answer. The kernel log contains no KASAN, lockdep, or `WARNING` report, even though the scenario unloads the module during a scan and during a connection.

## Cleanup

Nothing to do: the VM and its container are removed at the end. Delete `build/labs/L15/` if you no longer need the results.

## Going further

- Replace the two delayed works by `wiphy_delayed_work` (Linux 6.5 and later). Which locks and which `xchg()` become unnecessary?
- Add a second fake access point, and let the driver roam with `cfg80211_roamed()`.
- Answer ARP and ICMP echo requests in `toyfmac_start_xmit()`, so that the ping works.
