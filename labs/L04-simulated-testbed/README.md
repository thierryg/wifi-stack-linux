# L04. Build the simulated testbed

**Goal.** Put an access point and a station in separate network namespaces, connect them with WPA2, capture the traffic from a third radio, and decrypt it.

**Duration.** 30 minutes. **Module.** 4.

## Needs

- Docker, the `wifi-course/lab:7.3` image, and `/dev/kvm` if possible
- Helpers from `labs/common/env.sh`: `lab_ns NAME PHY`, `lab_wait SECONDS COMMAND`, `run COMMAND` (prints the command, then its output)

## Topology

| Node | Radio | Interface | Namespace | Address |
|---|---|---|---|---|
| Access point | phy0 | `wlan0` | `ap` | 192.0.2.1/24 |
| Station | phy1 | `wlan1` | `sta` | 192.0.2.2/24 |
| Sniffer | phy2 | `mon0` | root | none |

Without namespaces, the kernel would notice that both addresses are local and deliver the ping over loopback. Nothing would reach the simulated air.

## Steps

Work in `start/`, then run your version in the VM as often as you like:

```sh
labs/common/lab-run.sh L04 start        # your version, then the check
labs/common/lab-run.sh L04              # the reference solution
labs/common/lab-run.sh L04 shell        # a shell in the VM, to explore
```

Results land in `build/labs/L04/`: `run.log` is the output of your script, `check.log` the verdict.

1. **Station namespace.** Move `phy1`. An interface cannot move alone (`ip link set wlan1 netns` fails): the whole phy goes, with `iw phy phy1 set netns name sta`, which `lab_ns` runs for you.
2. **Sniffer.** Set `wlan2` down, add a monitor interface to `phy2`, set channel 6, and start `tcpdump` in the background. Do it *before* the station connects: without the 4-way handshake, the capture cannot be decrypted.
3. **Station.** Run wpa_supplicant in `sta`. `_wifi_wpas_conf FILE wpa2 "$SSID"` writes the configuration. Wait for `wpa_state=COMPLETED`, then save `wpa_cli -i wlan1 status` to `$OUT/sta-status.txt`.
4. **Traffic.** Ping 192.0.2.1 from `sta` at least five times. Save the output to `$OUT/ping.txt`.
5. **Decryption.** Stop `tcpdump`. Give tshark the passphrase and SSID, and write the ICMP lines to `$OUT/decrypted.txt`:

   ```sh
   tshark -r "$OUT/testbed.pcap" -o wlan.enable_decryption:TRUE \
       -o "uat:80211_keys:\"wpa-pwd\",\"$WIFI_PSK:$SSID\"" -Y icmp
   ```

## Expected result

From `build/labs/L04/run.log`:

```text
$ ip netns exec sta ping -c 5 -i 0.2 192.0.2.1
PING 192.0.2.1 (192.0.2.1) 56(84) bytes of data.
64 bytes from 192.0.2.1: icmp_seq=1 ttl=64 time=10.4 ms
64 bytes from 192.0.2.1: icmp_seq=2 ttl=64 time=1.64 ms
64 bytes from 192.0.2.1: icmp_seq=3 ttl=64 time=1.40 ms
64 bytes from 192.0.2.1: icmp_seq=4 ttl=64 time=0.796 ms
64 bytes from 192.0.2.1: icmp_seq=5 ttl=64 time=0.781 ms

--- 192.0.2.1 ping statistics ---
5 packets transmitted, 5 received, 0% packet loss, time 802ms
rtt min/avg/max/mdev = 0.781/2.995/10.359/3.696 ms
$ head -4 /work/out/decrypted.txt
   95   7.367945    192.0.2.2 → 192.0.2.1    ICMP 163 Echo (ping) request  id=0x0134, seq=1/256, ttl=64
   98   7.376990    192.0.2.1 → 192.0.2.2    ICMP 163 Echo (ping) reply    id=0x0134, seq=1/256, ttl=64 (request in 95)
  101   7.567744    192.0.2.2 → 192.0.2.1    ICMP 163 Echo (ping) request  id=0x0134, seq=2/512, ttl=64
  102   7.567884    192.0.2.1 → 192.0.2.2    ICMP 163 Echo (ping) reply    id=0x0134, seq=2/512, ttl=64 (request in 101)
$ tshark -r /work/out/testbed.pcap -Y eapol 2>/dev/null
   77   7.018325 02:00:00:00:00:00 → 02:00:00:00:01:00 EAPOL 159 Key (Message 1 of 4)
   78   7.022405 02:00:00:00:01:00 → 02:00:00:00:00:00 EAPOL 181 Key (Message 2 of 4)
   79   7.025611 02:00:00:00:00:00 → 02:00:00:00:01:00 EAPOL 215 Key (Message 3 of 4)
   80   7.029176 02:00:00:00:01:00 → 02:00:00:00:00:00 EAPOL 159 Key (Message 4 of 4)
$ tshark -r /work/out/testbed.pcap -Y icmp 2>/dev/null | wc -l
0
```

The last command counts the ICMP packets that are readable without the key.

## Cleanup

Nothing to undo: the virtual machine disappears with its radios. Delete `build/labs/L04` if you want.

## Going further

- Bring up `hwsim0` and capture there. What does it show that `mon0` does not?
- Start the sniffer after the station. Does tshark still decrypt? Then run `wpa_cli -i wlan1 reassociate` and try again.
- Switch to WPA3 (`wpa3` in both configuration helpers). The passphrase no longer decrypts the capture. Module 19 explains why.
