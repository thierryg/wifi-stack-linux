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
#include <string.h>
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

/* Multicast "scan" group: wait for the end of *our* interface's scan */
static int on_event(struct nl_msg *msg, void *arg)
{
	struct genlmsghdr *gnlh = nlmsg_data(nlmsg_hdr(msg));
	struct nlattr *tb[NL80211_ATTR_MAX + 1];
	struct event *ev = arg;

	nla_parse(tb, NL80211_ATTR_MAX, genlmsg_attrdata(gnlh, 0),
		  genlmsg_attrlen(gnlh, 0), NULL);
	if (!tb[NL80211_ATTR_IFINDEX] ||
	    nla_get_u32(tb[NL80211_ATTR_IFINDEX]) != ev->ifindex)
		return NL_SKIP;
	if (gnlh->cmd == NL80211_CMD_NEW_SCAN_RESULTS ||
	    gnlh->cmd == NL80211_CMD_SCAN_ABORTED)
		ev->cmd = gnlh->cmd;
	return NL_SKIP;
}

/* Elements are id, length, value. The buffer comes from the air: check every
 * length before using it, and never print an SSID raw. */
static void print_ssid(const unsigned char *ie, int len)
{
	while (len >= 2 && len >= 2 + ie[1]) {
		if (ie[0] == 0) {	/* SSID element */
			for (int i = 0; i < ie[1]; i++) {
				unsigned char c = ie[2 + i];

				if (c >= 0x20 && c < 0x7f && c != '\\')
					putchar(c);
				else
					printf("\\x%02x", c);
			}
			return;
		}
		len -= 2 + ie[1];
		ie += 2 + ie[1];
	}
}

static int on_bss(struct nl_msg *msg, void *arg)
{
	static struct nla_policy policy[NL80211_BSS_MAX + 1] = {
		[NL80211_BSS_BSSID] = { .type = NLA_UNSPEC, .minlen = 6 },
		[NL80211_BSS_FREQUENCY] = { .type = NLA_U32 },
		[NL80211_BSS_SIGNAL_MBM] = { .type = NLA_U32 },
		[NL80211_BSS_INFORMATION_ELEMENTS] = { .type = NLA_UNSPEC },
	};
	struct genlmsghdr *gnlh = nlmsg_data(nlmsg_hdr(msg));
	struct nlattr *tb[NL80211_ATTR_MAX + 1], *bss[NL80211_BSS_MAX + 1];
	const unsigned char *b;
	int *count = arg;

	nla_parse(tb, NL80211_ATTR_MAX, genlmsg_attrdata(gnlh, 0),
		  genlmsg_attrlen(gnlh, 0), NULL);
	if (!tb[NL80211_ATTR_BSS] ||
	    nla_parse_nested(bss, NL80211_BSS_MAX, tb[NL80211_ATTR_BSS], policy) ||
	    !bss[NL80211_BSS_BSSID] || !bss[NL80211_BSS_FREQUENCY])
		return NL_SKIP;

	b = nla_data(bss[NL80211_BSS_BSSID]);
	printf("%02x:%02x:%02x:%02x:%02x:%02x\t%u\t",
	       b[0], b[1], b[2], b[3], b[4], b[5],
	       nla_get_u32(bss[NL80211_BSS_FREQUENCY]));
	if (bss[NL80211_BSS_SIGNAL_MBM])	/* signed, in 1/100 dBm */
		printf("%.1f\t", (int)nla_get_u32(bss[NL80211_BSS_SIGNAL_MBM]) / 100.0);
	else
		printf("-\t");
	if (bss[NL80211_BSS_INFORMATION_ELEMENTS])
		print_ssid(nla_data(bss[NL80211_BSS_INFORMATION_ELEMENTS]),
			   nla_len(bss[NL80211_BSS_INFORMATION_ELEMENTS]));
	putchar('\n');
	(*count)++;
	return NL_SKIP;
}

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
	struct nl_msg *msg;
	struct nlattr *ssids;
	int family, group, ret = 1, count = 0;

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

	/* 1. Subscribe first. Events carry no sequence number we could check. */
	nl_socket_disable_seq_check(events);
	nl_socket_modify_cb(events, NL_CB_VALID, NL_CB_CUSTOM, on_event, &ev);
	if (nl_socket_add_membership(events, group)) {
		fprintf(stderr, "cannot join the scan group\n");
		goto out;
	}

	/* 2. Trigger an active scan: one empty SSID is the wildcard */
	msg = new_msg(family, NLM_F_ACK, NL80211_CMD_TRIGGER_SCAN, ev.ifindex);
	ssids = nla_nest_start(msg, NL80211_ATTR_SCAN_SSIDS);
	if (!ssids || nla_put(msg, 1, 0, ""))
		goto out;
	nla_nest_end(msg, ssids);
	ret = request(cmd, msg, NULL, NULL);
	if (ret) {
		/* -EPERM: no CAP_NET_ADMIN. -EBUSY: a scan is running. -ENETDOWN. */
		fprintf(stderr, "trigger scan: %s\n", strerror(-ret));
		ret = 1;
		goto out;
	}

	ret = 1;

	/* 3. The ACK only means "started". The event means "finished". */
	while (!ev.cmd)
		if (nl_recvmsgs_default(events) < 0) {
			fprintf(stderr, "lost the event socket\n");
			goto out;
		}
	fprintf(stderr, "event: %s\n", ev.cmd == NL80211_CMD_NEW_SCAN_RESULTS ?
		"NEW_SCAN_RESULTS" : "SCAN_ABORTED");
	if (ev.cmd != NL80211_CMD_NEW_SCAN_RESULTS)
		goto out;

	/* 4. Dump the BSS table */
	printf("bssid\tfreq\tsignal\tssid\n");
	ret = request(cmd, new_msg(family, NLM_F_DUMP, NL80211_CMD_GET_SCAN, ev.ifindex),
		      on_bss, &count);
	if (ret) {
		fprintf(stderr, "get scan: %s\n", strerror(-ret));
		ret = 1;
		goto out;
	}
	fprintf(stderr, "%d BSS\n", count);
out:
	nl_socket_free(events);
	nl_socket_free(cmd);
	return ret;
}
