// SPDX-License-Identifier: BSD-3-Clause
/*
 * scan.c - trigger a scan through nl80211 and print the BSS list.
 *
 *   gcc -Wall -Wextra -O2 -o scan scan.c $(pkg-config --cflags --libs libnl-genl-3.0)
 *   ./scan wlan1
 *
 * Two sockets: one for requests and their replies, one for multicast events.
 * Subscribing before the trigger closes the race with a very fast scan.
 */
#include <errno.h>
#include <net/if.h>
#include <stdio.h>
#include <stdlib.h>
#include <linux/nl80211.h>
#include <netlink/genl/ctrl.h>
#include <netlink/genl/genl.h>
#include <netlink/netlink.h>

struct event {
	unsigned int ifindex;
	int cmd;		/* the event that ended the scan, or 0 */
};

static int on_error(struct sockaddr_nl *who, struct nlmsgerr *err, void *arg)
{
	(void)who;
	*(int *)arg = err->error;
	return NL_STOP;
}

static int on_ack_or_done(struct nl_msg *msg, void *arg)
{
	(void)msg;
	*(int *)arg = 0;
	return NL_STOP;
}

/* Send msg, then receive until the kernel acknowledges it, ends the dump, or
 * reports an error. Returns 0 or a negative errno. Frees msg. */
static int request(struct nl_sock *sk, struct nl_msg *msg,
		   nl_recvmsg_msg_cb_t on_valid, void *arg)
{
	struct nl_cb *cb = nl_cb_alloc(NL_CB_DEFAULT);
	int status = 1, ret;

	if (!cb) {
		nlmsg_free(msg);
		return -ENOMEM;
	}
	nl_cb_err(cb, NL_CB_CUSTOM, on_error, &status);
	nl_cb_set(cb, NL_CB_ACK, NL_CB_CUSTOM, on_ack_or_done, &status);
	nl_cb_set(cb, NL_CB_FINISH, NL_CB_CUSTOM, on_ack_or_done, &status);
	if (on_valid)
		nl_cb_set(cb, NL_CB_VALID, NL_CB_CUSTOM, on_valid, arg);

	ret = nl_send_auto(sk, msg);
	nlmsg_free(msg);
	while (ret >= 0 && status > 0)
		ret = nl_recvmsgs(sk, cb);
	nl_cb_put(cb);
	/* libnl also returns its own code for an error message: prefer the errno */
	return status > 0 ? -EIO : status;
}

/* TODO 2: called for each event of the "scan" group. Parse the attributes with
 * nla_parse(), ignore other interfaces, and store NEW_SCAN_RESULTS or
 * SCAN_ABORTED in ev->cmd. */

/* TODO 4: called for each BSS of the dump. NL80211_ATTR_BSS is a nested
 * attribute that holds NL80211_BSS_BSSID, _FREQUENCY, _SIGNAL_MBM, and
 * _INFORMATION_ELEMENTS. Print: bssid TAB freq TAB signal TAB ssid.
 * Elements come from the air: check every length, and print each byte of the
 * SSID outside 0x20..0x7e, and the backslash, as \xNN. */

static struct nl_msg *new_msg(int family, int flags, int cmd, unsigned int ifindex)
{
	struct nl_msg *msg = nlmsg_alloc();

	if (!msg || !genlmsg_put(msg, NL_AUTO_PORT, NL_AUTO_SEQ, family, 0, flags, cmd, 0) ||
	    nla_put_u32(msg, NL80211_ATTR_IFINDEX, ifindex)) {
		fprintf(stderr, "out of memory\n");
		exit(1);
	}
	return msg;
}

int main(int argc, char **argv)
{
	struct nl_sock *cmd = nl_socket_alloc(), *events = nl_socket_alloc();
	struct event ev = { 0 };
	int family, group, ret = 1;

	if (argc != 2 || !(ev.ifindex = if_nametoindex(argv[1]))) {
		fprintf(stderr, "usage: scan INTERFACE\n");
		return 2;
	}
	if (!cmd || !events || genl_connect(cmd) || genl_connect(events)) {
		fprintf(stderr, "cannot open generic netlink\n");
		goto out;
	}
	/* The family number and the group number are assigned at run time */
	family = genl_ctrl_resolve(cmd, NL80211_GENL_NAME);
	group = genl_ctrl_resolve_grp(cmd, NL80211_GENL_NAME, NL80211_MULTICAST_GROUP_SCAN);
	if (family < 0 || group < 0) {
		fprintf(stderr, "no nl80211: is cfg80211 loaded?\n");
		goto out;
	}

	/* TODO 1: join the group on the event socket, before the trigger */
	(void)group;

	/* TODO 3: NL80211_CMD_TRIGGER_SCAN with one empty SSID in the nested
	 * attribute NL80211_ATTR_SCAN_SSIDS, then wait for ev.cmd */

	/* TODO 4: NL80211_CMD_GET_SCAN with NLM_F_DUMP */
	(void)new_msg;
	(void)request;
	printf("bssid\tfreq\tsignal\tssid\n");
	ret = 0;
out:
	nl_socket_free(events);
	nl_socket_free(cmd);
	return ret;
}
