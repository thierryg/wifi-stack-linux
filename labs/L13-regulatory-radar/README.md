# L13. Regulatory changes and a simulated radar

**Goal.** Watch how cfg80211 settles a regulatory domain from several sources, then put an access point on a DFS channel and make it leave when a radar appears. The station follows without a new association, and the channel stays unavailable afterwards.

**Duration.** 35 minutes. **Module.** 14.

## Needs

- Docker and the `wifi-course/lab:7.3` image
- `net/wireless/reg.c`, `net/mac80211/mlme.c`, and the DFS code of Linux 7.3
- `iw`, `hostapd`, and `wpa_supplicant` from the lab image
- `mac80211_hwsim`, loaded twice: once with `regtest=3` (two driver hints), once plain

::: security
This is a regulatory lab. The radar is injected through `dfs_simulate_radar` in debugfs; no pulse is transmitted, and nothing leaves the simulated radios. Never test DFS by emitting on a real 5 GHz channel: a radar channel may carry weather or military radar, and transmitting on it is illegal in most regions. Keep every step on `mac80211_hwsim`.
:::

## Steps

Work in `start/`, then run your version in the VM as often as you like:

```sh
labs/common/lab-run.sh L13 start        # your version, then the check
labs/common/lab-run.sh L13              # the reference solution
labs/common/lab-run.sh L13 shell        # a shell in the VM, to explore
```

Results land in `build/labs/L13/`: `run.log` is the output of your script, `check.log` the verdict.

The start script runs in two parts. Part A loads three radios with `regtest=3`, which makes two of them send conflicting driver hints. Part B reloads the stack with two plain radios, brings up an access point, and connects a station. Four TODO items are yours.

1. **Two driver hints intersect (A1).** With `regtest=3`, two radios ask cfg80211 for two different countries. The core keeps the common part of both, and `iw reg get` then reports the country as `98`: the marker of an intersection. Wait until the global domain shows `98`, then save `iw reg get` to `$OUT/reg-driver-hints.txt`.
2. **User hints on bare radios (A2).** An intersection is sticky: once set, cfg80211 ignores later user hints. The script has already reloaded the modules with two plain radios for you. For each of `US`, `FR`, `JP`, set the country with `iw reg set`, wait for the global domain to change, and read `iw phy <phy> channels`. Write `$OUT/channels.tsv` with one `country<TAB>channel<TAB>state` line per country for channels 12, 14, 36, 52, 100, and 149. The three tables must differ: the 2.4 GHz edges and the 5 GHz allocations are not the same in the US, France, and Japan.
3. **AP on a DFS channel (B1).** The start config puts hostapd on channel 36 to avoid the subject. Change it to channel 52 (5260 MHz), start hostapd, and wait for the channel availability check (CAC) to end. hostapd logs `DFS-CAC-COMPLETED success=1 freq=5260` after about 60 seconds of silent listening, then `AP-ENABLED`. Save `iw dev wlan0 info` to `$OUT/ap-before.txt`; it must read `channel 52 (5260 MHz)`.
4. **Radar, then the aftermath (B3).** A station is already connected on 5260 MHz. Find the AP's phy, write `1` to `/sys/kernel/debug/ieee80211/<phy>/hwsim/dfs_simulate_radar`, and wait. hostapd logs `DFS-RADAR-DETECTED freq=5260`, picks a new channel (`DFS-NEW-CHANNEL`), announces the switch, and leaves channel 52 within ten seconds. When the AP is off channel 52, record:
   - `$OUT/ap-after.txt` from `iw dev wlan0 info` (now on a non-DFS channel),
   - `$OUT/sta-after.txt` from `iw dev wlan1 link` (same frequency as the AP),
   - `$OUT/channel52-after.txt` from `iw phy <phy> channels`, the block around `[52]`.

   The station must have moved with the AP and not re-associated: `wpas.log` holds exactly one `CTRL-EVENT-CONNECTED`.

## Expected result

Part A, the intersection and three different channel tables (excerpt from the reference run):

```text
## A1. Two drivers ask for two different countries
global
country 98: DFS-UNSET
...
## A2. The user hint, on radios without a driver hint
country	channel	state
US	12	enabled,no-IR
US	14	absent
US	52	enabled,radar
US	149	enabled
FR	14	absent
FR	52	enabled,radar
FR	149	absent
JP	14	enabled,no-IR
JP	52	enabled,radar
```

Part B, the radar and the move off channel 52:

```text
DFS-CAC-COMPLETED success=1 freq=5260 ht_enabled=1 ...
AP-ENABLED
DFS-RADAR-DETECTED freq=5260 ht_enabled=1 chan_offset=0 chan_width=1 cf1=5260
DFS-NEW-CHANNEL freq=5180 chan_width=1 cf1=5180
CTRL-EVENT-CHANNEL-SWITCH ... freq=5180
```

`ap-after.txt` shows `channel 36 (5180 MHz)`, `sta-after.txt` shows `freq: 5180`, and `channel52-after.txt`:

```text
	* 5260 MHz [52]
	  Maximum TX power: 23.0 dBm
	  No IR
	  Radar detection
	  DFS state: unavailable (for 1800 sec)
	  DFS CAC time: 60000 ms
```

The station never re-associated: one `CTRL-EVENT-CONNECTED` in `wpas.log`. The answers are in `trainer.md`.

## Cleanup

Nothing to undo: the virtual machine disappears with its radios. Delete `build/labs/L13` if you want.

## Going further

- Read the DFS state of channel 52 again 30 minutes later (or shorten `IEEE80211_DFS_MIN_NOP_TIME_MS` in a local build). It returns to `usable`, not `available`: the CAC has to run again.
- Set `enable_background_radar=1` in the AP config and watch for `DFS-CAC-START` on the next channel while the AP is still serving. `mac80211_hwsim` implements `set_radar_background` in 7.3.
- Announce a country element from a rogue AP (`country_code=` on a second hostapd) and see whether the station's domain changes. A `REGULATORY_STRICT_REG` or self-managed driver bounds the damage.
- Compare `iw reg get` after `regtest=3` with `regtest=1` (one driver hint): a single hint replaces the core domain instead of intersecting, and no `98` appears.

::: older
Linux 6.1 behaves the same for the intersection and the non-occupancy period. Two differences are worth knowing: the exact hostapd event strings depend on the hostap version, not the kernel, and some older self-managed drivers did not propagate the DFS state between radios of the same region (`regulatory_propagate_dfs_state()` was added and refined over several releases). Always confirm the CAC duration and the DFS state names on your own kernel.
:::
