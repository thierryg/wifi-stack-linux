---
module: 4
title: Lab environment and first capture
part: I
minutes: 60
slides: 12
labs: L04
kernel: 7.3
---

## How can Wi-Fi be studied without a radio?

After this module you can:

- say what `mac80211_hwsim` simulates, and what it cannot show
- build an isolated testbed with one namespace per station
- choose the capture point that answers a given question
- decrypt your own lab traffic
- select a physical adapter, and use it without disturbing others

::: notes
The lab is a virtual machine. It runs Linux 7.3 with debugging options, on simulated radios, inside a container that has all the tools. Nothing is installed on the host, no frame reaches the air, and every participant gets the same result.

`labs/common/lab-run.sh L04 shell` opens a shell in that machine. The repository is copied to `/work`, and results go to `$OUT`. The scripts source `labs/common/env.sh`, which loads the radios and defines the helpers used in this module: `lab_ns`, `lab_wait`, `wifi_ap`, `wifi_sta`, and `wifi_monitor`.

Versions are pinned in `labs/versions.lock`: kernel, hostapd and wpa_supplicant 2.12.2, and the wmediumd commit. When a lab behaves differently on two computers, compare these first, then check that `/dev/kvm` is available. Without it, QEMU emulates the processor, everything is much slower, and timeouts expire.
:::

## hwsim replaces the radio, not the stack

| Real code | Simulated | Not present |
|---|---|---|
| nl80211, cfg80211, mac80211 | the driver and its medium | firmware, DMA, bus |
| hostapd, wpa_supplicant, iwd | signal: a constant plus TX power | fading, interference |
| ciphers, in software | ACK: "somebody was on that channel" | contention, airtime |
| scan, association, roaming logic | radar event, through debugfs | real throughput |

```sh
modprobe mac80211_hwsim radios=4 mlo=1     # also: channels=, multi_radio=
```

::: notes
`mac80211_hwsim` is a mac80211 driver. Its `.tx` callback copies the frame to every other simulated radio that listens on the same frequency. For everything above the driver, nothing is different, which makes it the main test tool of hostap and of the kernel developers.

Know the limits before you draw a conclusion:

- The signal is `rx_rssi` plus the transmit power: -50 + 20 = -30 dBm by default. The value is adjustable in debugfs, for each radio.
- In the default mode a frame is never lost. The code says so: `TODO: simulate optional packet loss`.
- Rates appear in the statistics, but a frame takes no time. A throughput test measures your CPU.
- The channel comparison looks only at the center frequency of the primary channel. Two radios with different widths still hear each other.

The simulator answers questions about *logic*: states, frames, keys, events. It cannot answer questions about *performance or RF*. Keep that distinction in every report.
:::

## One namespace per station makes traffic cross the medium

![D07. Lab topology: namespaces, simulated medium, capture points](../diagrams/D07-lab-topology.mmd)

::: notes
Put two stations in the same network namespace, give them addresses, and ping one from the other. It works, and no frame is transmitted: the kernel sees that both addresses are local, and uses the loopback path. Namespaces solve that.

A `phy` moves as a whole, with all its interfaces:

    ip netns add sta
    iw phy phy1 set netns name sta

The helper `lab_ns sta phy1` does this, and also brings up the loopback. An interface cannot move alone, because the netdev belongs to the wiphy. `ip link set wlan1 netns sta` is refused.

A driver must allow it: `iw phy` lists `set_wiphy_netns` when the wiphy has `WIPHY_FLAG_NETNS_OK`. mac80211 always sets the flag.

After the move, a daemon must run inside the namespace: `ip netns exec sta wpa_supplicant ...`. nl80211 answers only for devices of the caller's namespace, so `iw dev` in the root namespace no longer shows `wlan1`.

The medium is not divided. Radios created by the same module load belong to the same group, and hear each other from any namespace.
:::

## wmediumd adds loss, distance, and time

```text
# /tmp/wmediumd.cfg: station 1 is far from the access point (station 0)
ifaces : {
  ids = [ "02:00:00:00:00:00", "02:00:00:00:01:00", "02:00:00:00:02:00" ];
  links = ( (0, 1, 8), (0, 2, 30), (1, 2, 0) );      # SNR in dB
};
```

`wmediumd -c /tmp/wmediumd.cfg &`, before the daemons, in the root namespace

- Models: SNR per link, fixed loss (`prob`), positions (`path_loss`)
- Here 1 and 2 cannot hear each other: a hidden node

::: notes
wmediumd is a user-space program (<https://github.com/bcopeland/wmediumd>). It registers with hwsim through a netlink command, `HWSIM_CMD_REGISTER`. From then on, hwsim sends it every frame, and the daemon decides who receives it, when, and with which signal. When it exits, hwsim returns to the perfect medium.

Facts to know, from its source at the commit used in the lab:

- A link that is not listed has an SNR of 30 dB. The noise floor is fixed at -91 dBm, so 30 dB is reported as -61 dBm.
- A link is symmetrical unless both directions are listed.
- Loss is computed from the SNR, the rate, and the length, with formulas for the *legacy* rates only. HT, VHT, HE, and EHT rates are not modeled, so do not evaluate rate control with it.
- Its rate table assumes OFDM: prefer 5 GHz channels.
- It must run in the namespace where the module was loaded.
- hwsim refuses the registration if a radio was created with `channels` greater than 1.

In the course VM, an SNR of 25 gives a signal of -66 dBm, and an SNR of 5 gives -86 dBm. The five pings passed in both cases, and at -86 dBm the station still reported 104 Mb/s. No real link does that: results are plausible, not measurements.
:::

## Four capture points answer four questions

| Capture on | Shows | Use it for |
|---|---|---|
| `wlan1` | decrypted Ethernet frames | IP problems |
| `mon0`, monitor type | 802.11 + radiotap, one channel | management frames, retries |
| `hwsim0` | every frame of every radio, any channel | simulator only |
| `nlmon0` | netlink messages | daemon to kernel dialogue |

```sh
iw phy phy2 interface add mon0 type monitor
ip link set wlan2 down; ip link set mon0 up; iw dev mon0 set freq 5180
ip link add nlmon0 type nlmon; ip link set nlmon0 up
```

::: notes
*Radiotap* is a header that the kernel adds in front of a captured frame: rate, channel, signal, flags. It did not travel on the air. It is a report by the driver, so its quality depends on the driver. A missing field means "not reported".

`hwsim0` is not a Wi-Fi interface but a tap on the simulated medium. It is down by default. Its radiotap header is minimal: no signal, and only a legacy rate. `mon0` has more fields. Use `hwsim0` to see everything, and `mon0` to work as you would with real hardware.

A monitor interface on a busy radio follows the channel of the connection. For a free choice of channel, dedicate a radio, as the lab does with `phy2`.

`nlmon` is the least known and the most useful for this course. It records the netlink traffic of its namespace, and Wireshark decodes nl80211. You see the exact request that a daemon sent, attribute by attribute, and the error that came back. The module is generic (`CONFIG_NLMON`), and works on real systems too.

::: security
An nlmon capture contains key material: `NL80211_CMD_NEW_KEY` carries the keys in clear. Handle the file as a secret.
:::
:::

## You can decrypt what you hold the keys for

WPA2-Personal: passphrase, SSID, **and** the 4-way handshake in the file

```sh
tshark -r wpa2.pcap -o wlan.enable_decryption:TRUE \
  -o 'uat:80211_keys:"wpa-pwd","labpass123:lab-wpa2"' -Y icmp
```

WPA3-SAE: the passphrase is not enough; ask your own AP for the PMK

```sh
hostapd_cli -i wlan0 raw GET_PMK 02:00:00:00:01:00     # test builds only
tshark -r wpa3.pcap -o wlan.enable_decryption:TRUE \
  -o 'uat:80211_keys:"wpa-psk","<64 hex digits>"' -Y icmp
```

::: notes
With WPA2-Personal, the pairwise master key (PMK) is computed from the passphrase and the SSID. The capture must also contain the handshake, since the session key depends on two random numbers exchanged in it. Start the capture before the association, or force a new one.

In the course VM, the first command printed (lines shortened):

    218  18.927853  10.9.0.2 → 10.9.0.1  ICMP 163 Echo (ping) request [...]
    221  18.931497  10.9.0.1 → 10.9.0.2  ICMP 163 Echo (ping) reply   [...]

With SAE, each association produces a new PMK from an ephemeral Diffie-Hellman exchange. The passphrase and the capture do not reveal it. That property is *forward secrecy*, and this exercise demonstrates it well: the same command that opened the WPA2 capture finds nothing in the WPA3 one.

`GET_PMK` exists only when hostapd is compiled with `CONFIG_TESTING_OPTIONS`, as in the lab image. On an ordinary build, the debug log with `-K` prints key material. Neither belongs in a product.

In the graphical Wireshark, the same settings are under Preferences, Protocols, IEEE 802.11, Decryption keys.

::: security
Decrypt only traffic from your own network, or with written permission. Delete the keys and the captures at the end of the session.
:::
:::

## The course kernel is built to explain itself

| Option | Gives | Used in |
|---|---|---|
| `MAC80211_DEBUGFS`, `CFG80211_DEBUGFS` | state of phys, stations, keys, queues | Modules 5 to 13 |
| `FUNCTION_GRAPH_TRACER`, `KPROBE_EVENTS`, `DEBUG_INFO_BTF` | `trace-cmd`, `bpftrace` | L07 to L09, L20 |
| `MAC80211_MESSAGE_TRACING` | mac80211 debug messages as trace events | Module 21 |
| `PROVE_LOCKING`, `DEBUG_ATOMIC_SLEEP` | locking errors | L15, L16 |
| `KASAN` | memory errors | Modules 17, 24 |
| `CFG80211_KUNIT_TEST`, `MAC80211_KUNIT_TEST` | unit tests | L23 |

Fragments: `lab/wifi.fragment`, then `labs/common/course.fragment`

::: notes
A configuration *fragment* is a short list of options that is merged into a base configuration. `merge_config.sh` applies it, and `olddefconfig` then resolves dependencies, sometimes by dropping an option without an error. `lab/config-check.sh` compares the fragment with the final result and stops the build if an option is missing. Copy this idea into your Yocto or Buildroot layer.

This configuration costs a lot. KASAN alone can halve the speed and needs much more memory, and lockdep adds work to every lock. Do not measure performance on it, and do not ship it.

Two of these options have a place in production. BTF is type information that costs a few megabytes and allows modern tracing. Function tracing costs almost nothing while it is off. Module 21 discusses what a product should keep.

::: embedded
debugfs is a debug interface with a large attack surface. In a product, disable it, or do not mount it.
:::
:::

## Choose a physical adapter by its driver

| Criterion | How to check |
|---|---|
| Driver in the mainline tree | `drivers/net/wireless/`, `modinfo` |
| Uses mac80211 | `authenticate` and `associate` in `iw phy` |
| Monitor mode | "Supported interface modes" in `iw phy` |
| Active monitor (acknowledges) | "active monitor" in `iw phy` |
| Access point mode, combinations | "valid interface combinations" |
| Firmware available | linux-firmware package, `modinfo -F firmware` |
| Who controls the country | `iw reg get`: "self-managed" or global |

::: notes
Buy a chipset, not a box. Vendors change the chip inside the same product name, so check the USB identifier (`lsusb`) as soon as the adapter arrives.

Families with a mainline USB driver based on mac80211, in Linux 7.3:

- MediaTek MT7921 (`mt7921u`, Wi-Fi 6 and 6E) and MT7925 (`mt7925u`, Wi-Fi 7)
- Realtek 88xx USB parts in `rtw88`, and 885x and 8922 parts in `rtw89`
- Qualcomm Atheros AR9271 with `ath9k_htc`: old, 2.4 GHz only

Not every device in a family has every feature, so check the table on the device itself. A driver may also declare monitor mode and show no control frames, or no frames from 6 GHz.

"Self-managed" means that the driver decides the regulatory rules and `iw reg set` has no effect. iwlwifi, ath11k, and ath12k are examples. It matters if you need an access point on a specific channel.

The course VM contains only the simulated driver. For a physical adapter, use a separate Linux machine with a recent distribution kernel.
:::

## Keep a real radio away from other people's networks

1. **Permission** in writing, for the place, the band, and the dates
2. **Containment**: shielded box, or cables with attenuators; not "low power in an office"
3. **Own equipment only**: a dedicated SSID, both ends under your control
4. **True regulatory domain**: never set another country to unlock a channel
5. **No disruptive frame** outside `mac80211_hwsim` or the shielded box
6. **Filter at capture**: keep only your BSSIDs, and delete the files afterward

::: notes
Receiving is not harmless either. A monitor capture in a public place records addresses and habits of people who did not agree. In Europe, MAC addresses count as personal data in many situations, so ask your legal department before you capture, and filter from the start:

    tcpdump -i mon0 -w lab.pcap 'wlan host 02:00:00:00:00:00'

A cabled setup is cheap and repeatable. Connect the two devices through coaxial cable with 40 to 60 dB of fixed attenuation, and terminate unused antenna ports. Without attenuation, the receiver saturates and may be damaged. A device without connectors needs a shielded box. Check it: scan from inside, and no neighbor should appear.

Reducing the transmit power does not isolate. At 0 dBm, a radio is still received in the next room.

The deauthentication and malformed frame exercises of Modules 20 and 24 run only on simulated radios. That is a rule of the course, not advice.
:::

## Source walk: how a simulated frame travels

| Read, in `mac80211_hwsim_main.c` | Question to answer |
|---|---|
| `mac80211_hwsim_tx_frame_no_nl()` | Which receivers are skipped, and why? |
| `hwsim_chans_compat()` | What does it ignore? |
| `mac80211_hwsim_monitor_rx()` | Which radiotap fields exist on `hwsim0`? |
| `hwsim_register_received_nl()` | When is wmediumd refused? |
| `hwsim_exit_net()` | What happens to a phy when its namespace dies? |

::: notes
Allow ten minutes. The file is `drivers/net/wireless/virtual/mac80211_hwsim_main.c`, about 7700 lines. It is a complete mac80211 driver without hardware details, so it is also the best example to read before Module 17.

The answer to the last question is useful in scripts. Radios created at module load belong to the initial namespace, and return to it when the namespace is deleted. Radios created from inside another namespace are destroyed with it. A lab script can therefore clean up with `ip netns del`.

In `mac80211_hwsim_tx_frame_no_nl()`, notice that the acknowledgment is the return value of the loop: a frame is "acknowledged" if a started radio on the channel owns the destination address. No ACK frame travels, but the monitor function writes one to `hwsim0` for the benefit of the reader.
:::

## Common mistakes

- Measuring throughput or latency on `mac80211_hwsim`
- Two stations in one namespace, and a ping that never touches Wi-Fi
- Starting the capture after the 4-way handshake
- Forgetting that `hwsim0` is down by default
- Buying an adapter that needs an out-of-tree driver
- Believing that low transmit power is isolation

::: notes
The second mistake is the most frequent in home-made testbeds. A quick test: watch the transmit counter of `iw dev wlan1 station dump` during the ping. If it does not move, the traffic is local.

Lab L04 follows this slide (30 minutes). Participants build the topology of diagram D07 by hand: two namespaces, a WPA2 access point, a station, a ping, and a capture that they decrypt. They then check their work with `check.sh`.

Everybody must finish this lab, because the others build on it. Plan ten minutes of margin, mostly for machines without access to `/dev/kvm`: the user must belong to the `kvm` group, and nested virtualization must be enabled in a cloud instance.
:::

## Summary and review questions

The simulator runs the real stack on a perfect medium. Namespaces separate the stations, and four capture points show each layer.

1. Name two properties that hwsim cannot show.
2. Why use `iw phy ... set netns` and not `ip link set ... netns`?
3. Which capture shows an nl80211 error?
4. Why does the passphrase not decrypt a WPA3 capture?
5. What does wmediumd need in order to start?
6. Which adapter property matters more than its data sheet?

::: notes
**Answers**

1. Any two of: throughput, contention, fading, interference, firmware behavior, power consumption.
2. The interface belongs to the wiphy, so the kernel refuses to move it alone.
3. `nlmon`, in the namespace of the program.
4. SAE derives a new PMK from an ephemeral key exchange. The passphrase only authenticates that exchange.
5. The hwsim module loaded with single-channel radios, a configuration with their addresses, and the same namespace as the module.
6. Its driver: in the mainline tree, based on mac80211, with firmware available.
:::
