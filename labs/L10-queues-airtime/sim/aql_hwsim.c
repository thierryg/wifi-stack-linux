// SPDX-License-Identifier: GPL-2.0
/*
 * aql_hwsim.c - let mac80211 apply Airtime Queue Limits to a hwsim radio.
 *
 * Lab L10 only. mac80211 applies AQL when the driver declares
 * NL80211_EXT_FEATURE_AQL (net/mac80211/tx.c, ieee80211_txq_airtime_check()).
 * mac80211_hwsim does not declare it in Linux 7.3, so this module sets the bit
 * from outside, before any station associates. Never do this on a real radio:
 * the declaration is a promise that the driver reports every frame it sent.
 */
#include <linux/module.h>
#include <linux/netdevice.h>
#include <linux/rtnetlink.h>
#include <net/cfg80211.h>

static char *ifname = "wlan0";
module_param(ifname, charp, 0444);
MODULE_PARM_DESC(ifname, "interface of the hwsim radio, in the initial namespace");

static int __init aql_hwsim_init(void)
{
	struct net_device *dev;
	int err = -ENODEV;

	rtnl_lock();
	dev = __dev_get_by_name(&init_net, ifname);
	if (dev && dev->ieee80211_ptr) {
		struct wiphy *wiphy = dev->ieee80211_ptr->wiphy;

		wiphy_ext_feature_set(wiphy, NL80211_EXT_FEATURE_AQL);
		pr_info("AQL declared for %s\n", wiphy_name(wiphy));
		err = 0;
	}
	rtnl_unlock();
	return err;
}

static void __exit aql_hwsim_exit(void)
{
	/* The bit stays set: clearing it with frames in flight would leave the
	 * pending airtime of the stations unbalanced.
	 */
}

module_init(aql_hwsim_init);
module_exit(aql_hwsim_exit);
MODULE_DESCRIPTION("Declare AQL support on a mac80211_hwsim radio (lab L10)");
MODULE_LICENSE("GPL");
