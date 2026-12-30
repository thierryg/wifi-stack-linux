# L06. Write an nl80211 client

**Goal.** Write a C program that triggers a scan, waits until it is finished, and prints the BSS list, using only libnl.

**Duration.** 45 minutes. **Module.** 6.

## Needs

- Docker and the `wifi-course/lab:7.3` image (gcc and `libnl-genl-3-dev` are inside)
- `include/uapi/linux/nl80211.h` open in an editor: it is the reference for each command and attribute (*stable UAPI*)

## Steps

Work in `start/`, then run your version in the VM as often as you like:

```sh
labs/common/lab-run.sh L06 start        # your version, then the check
labs/common/lab-run.sh L06              # the reference solution
labs/common/lab-run.sh L06 shell        # a shell in the VM, to explore
```

Results land in `build/labs/L06/`: `run.log` is the output of your script, `check.log` the verdict.

`setup.sh` starts two access points: `lab-one` on channel 6, and one on channel 36 whose SSID contains a terminal escape sequence. `start/scan.c` compiles. It opens two sockets, resolves the family and the `scan` multicast group, and provides `request()`, which sends a message and waits for the kernel's verdict.

1. **Subscribe.** Join the group on the `events` socket. Disable sequence checking on it, because events answer no request. Do this before step 3: a scan can finish before a late subscriber listens.
2. **Event callback.** Parse the attributes. Ignore other interfaces. Remember `NL80211_CMD_NEW_SCAN_RESULTS` or `NL80211_CMD_SCAN_ABORTED`.
3. **Trigger.** Send `NL80211_CMD_TRIGGER_SCAN` with one empty SSID nested in `NL80211_ATTR_SCAN_SSIDS`: it is the wildcard, which makes the scan active. Then wait for the event.
4. **Dump.** Send `NL80211_CMD_GET_SCAN` with `NLM_F_DUMP`. For each BSS, print the BSSID, frequency, signal in dBm, and SSID, separated by tabs, below the header line.

::: security
The information elements come from the air. Check each length before you use it. Print every SSID byte outside 0x20 to 0x7e, and the backslash, as `\xNN`: a raw SSID can control the terminal of the person who runs your tool.
:::

The program is compiled with AddressSanitizer and `-Wall -Wextra`. Warnings fail the check.

## Expected result

From `build/labs/L06/run.log`:

```text
event: NEW_SCAN_RESULTS
2 BSS
bssid	freq	signal	ssid
02:00:00:00:00:00	2437	-30.0	lab-one
02:00:00:00:02:00	5180	-27.0	esc\x1b[31mred
```

`iw event`, recorded at the same time, shows what the kernel announced: the scan took 12 seconds, long after the trigger was acknowledged.

```text
1798549197.376578: wlan1 (phy #1): scan started
1798549209.301897: wlan1 (phy #1): scan finished: 2412 2417 2422 2427 24 [...]
```

Run without privileges, the same program reports the kernel's error:

```text
$ setpriv --reuid 65534 --clear-groups /work/out/scan wlan1
trigger scan: Operation not permitted
[exit status 1]
```

## Cleanup

Nothing to undo: the virtual machine disappears with its radios. Delete `build/labs/L06` if you want.

## Going further

- Limit the scan to one channel with `NL80211_ATTR_SCAN_FREQUENCIES` and measure the difference.
- Enable extended ACK (`NETLINK_EXT_ACK`) and print `NLMSGERR_ATTR_MSG` when a request fails.
- Capture your own requests on an `nlmon` interface and open them in Wireshark.
