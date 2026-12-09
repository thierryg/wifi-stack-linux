/*
 * nl80211-dump.c - list the Wi-Fi interfaces and their configuration through
 * the nl80211 netlink API with libnl, the way `iw dev` does.
 *
 * It opens a generic-netlink socket to the "nl80211" family and sends a dump
 * of NL80211_CMD_GET_INTERFACE; for each interface the callback prints the
 * name, wiphy index, interface type and, if associated, the frequency.
 *
 * This is the lowest-level, most capable Wi-Fi API on Linux (no root needed
 * for a read-only dump). To go further, replace the command with
 * NL80211_CMD_GET_WIPHY (capabilities), TRIGGER_SCAN/GET_SCAN (scanning) or
 * GET_STATION (per-peer stats); see Annex E.
 *
 * Build: gcc -Wall -O2 -o nl80211-dump nl80211-dump.c \
 *            $(pkg-config --cflags --libs libnl-genl-3.0)
 * Run:   ./nl80211-dump
 */
#include <stdio.h>
#include <stdlib.h>
#include <net/if.h>
#include <netlink/netlink.h>
#include <netlink/genl/genl.h>
#include <netlink/genl/ctrl.h>
#include <linux/nl80211.h>

static const char *iftype(unsigned int t)
{
	switch (t) {
	case NL80211_IFTYPE_STATION:   return "managed";
	case NL80211_IFTYPE_AP:        return "AP";
	case NL80211_IFTYPE_MONITOR:   return "monitor";
	case NL80211_IFTYPE_MESH_POINT:return "mesh";
	case NL80211_IFTYPE_ADHOC:     return "ibss";
	case NL80211_IFTYPE_P2P_CLIENT:return "p2p-client";
	case NL80211_IFTYPE_P2P_GO:    return "p2p-go";
	default:                       return "other";
	}
}

/* Called once per interface in the dump. */
static int on_interface(struct nl_msg *msg, void *arg)
{
	struct nlattr *tb[NL80211_ATTR_MAX + 1];
	struct genlmsghdr *gnlh = nlmsg_data(nlmsg_hdr(msg));
	(void)arg;

	nla_parse(tb, NL80211_ATTR_MAX, genlmsg_attrdata(gnlh, 0),
		  genlmsg_attrlen(gnlh, 0), NULL);

	const char *name = tb[NL80211_ATTR_IFNAME] ? nla_get_string(tb[NL80211_ATTR_IFNAME]) : "?";
	unsigned int wiphy = tb[NL80211_ATTR_WIPHY] ? nla_get_u32(tb[NL80211_ATTR_WIPHY]) : 0;
	unsigned int type  = tb[NL80211_ATTR_IFTYPE] ? nla_get_u32(tb[NL80211_ATTR_IFTYPE]) : 0;

	printf("%-10s  phy#%u  type=%-9s", name, wiphy, iftype(type));
	if (tb[NL80211_ATTR_WIPHY_FREQ])
		printf("  freq=%u MHz", nla_get_u32(tb[NL80211_ATTR_WIPHY_FREQ]));
	if (tb[NL80211_ATTR_MAC]) {
		unsigned char *m = nla_data(tb[NL80211_ATTR_MAC]);
		printf("  mac=%02x:%02x:%02x:%02x:%02x:%02x",
		       m[0], m[1], m[2], m[3], m[4], m[5]);
	}
	printf("\n");
	return NL_SKIP;
}

int main(void)
{
	struct nl_sock *sk = nl_socket_alloc();
	if (!sk) { fprintf(stderr, "nl_socket_alloc failed\n"); return 1; }

	if (genl_connect(sk)) { fprintf(stderr, "genl_connect failed\n"); return 1; }

	int family = genl_ctrl_resolve(sk, "nl80211");
	if (family < 0) { fprintf(stderr, "nl80211 family not found (no Wi-Fi stack?)\n"); return 1; }

	nl_socket_modify_cb(sk, NL_CB_VALID, NL_CB_CUSTOM, on_interface, NULL);

	struct nl_msg *msg = nlmsg_alloc();
	if (!msg) { fprintf(stderr, "nlmsg_alloc failed\n"); return 1; }
	/* NLM_F_DUMP -> every interface */
	genlmsg_put(msg, 0, 0, family, 0, NLM_F_DUMP, NL80211_CMD_GET_INTERFACE, 0);

	if (nl_send_auto(sk, msg) < 0) { fprintf(stderr, "nl_send failed\n"); return 1; }
	nl_recvmsgs_default(sk);          /* runs on_interface for each reply */

	nlmsg_free(msg);
	nl_socket_free(sk);
	return 0;
}
