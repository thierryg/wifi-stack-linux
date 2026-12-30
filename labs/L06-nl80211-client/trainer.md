# L06 trainer notes

**Timing.** 5 minutes to read `start/scan.c`, 10 per step, 0 to 10 for the extensions. Pair programming works well here.

## Usual failures

- **The program hangs.** It joined the group after the trigger, or it waits for the event of another interface, or it used the `cmd` socket for events with sequence checking enabled.
- **`Device or resource busy`.** A scan is already running. A real tool waits for the running scan, then retries.
- **`Input/output error` instead of the real error.** libnl returns its own error code from `nl_recvmsgs()` *and* calls the error callback. `request()` gives priority to the errno from the kernel.
- **Signal of 42949643 dBm.** `NL80211_BSS_SIGNAL_MBM` is a signed value in a 32-bit attribute. Convert to `int` before dividing.
- **SSID cut or with garbage.** The SSID is not a C string: it has a length, and may contain zero bytes.

## Answers

- **Why two sockets?** An event may arrive between a request and its reply. With one socket, each receive loop must handle both kinds of message. Two sockets keep the logic apart.
- **What does the ACK of the trigger mean?** The request was valid and the scan started. The end is announced on the multicast group.
- **Which privilege?** `NL80211_CMD_TRIGGER_SCAN` requires `CAP_NET_ADMIN` in the user namespace that owns the network namespace. `NL80211_CMD_GET_SCAN` does not.
- **Why 12 seconds?** The simulated radio scans every channel of its bands in software, S1G included.

`check.sh` looks at the scan events recorded by `iw event`, so a program that prints cached results without a new scan fails. `start/` passes two criteria of seven: it compiles and exits with status 0.
