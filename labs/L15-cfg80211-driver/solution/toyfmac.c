// SPDX-License-Identifier: GPL-2.0
/*
 * toyfmac - the smallest useful cfg80211 FullMAC driver.
 *
 * In a real FullMAC device the firmware scans, authenticates, associates and
 * runs the 802.11 state machines; the driver translates cfg80211 requests into
 * firmware commands, and firmware events into cfg80211 calls. Here two delayed
 * works play the firmware. They "hear" one open network, "toy-ap".
 *
 * Teaching code for a lab VM. It never touches a radio.
 */
#define pr_fmt(fmt) KBUILD_MODNAME ": " fmt

#include <linux/etherdevice.h>
#include <linux/ethtool.h>
#include <linux/ieee80211.h>
#include <linux/ktime.h>
#include <linux/math64.h>
#include <linux/module.h>
#include <linux/netdevice.h>
#include <linux/platform_device.h>
#include <linux/version.h>
#include <linux/workqueue.h>
#include <net/cfg80211.h>

#define TOY_SSID	"toy-ap"
#define TOY_SSID_LEN	(sizeof(TOY_SSID) - 1)
#define TOY_CHANNEL	6
#define TOY_SIGNAL_DBM	(-42)

static const u8 toy_bssid[ETH_ALEN] = { 0x02, 0x00, 0x00, 0x15, 0x00, 0x01 };

static unsigned int scan_ms = 200;
module_param(scan_ms, uint, 0444);
MODULE_PARM_DESC(scan_ms, "simulated scan duration, in milliseconds");

static unsigned int connect_ms = 100;
module_param(connect_ms, uint, 0444);
MODULE_PARM_DESC(connect_ms, "simulated connection delay, in milliseconds");

/**
 * struct toyfmac - one device
 * @wiphy: the radio, as cfg80211 sees it; this structure is its private data
 * @wdev: the wireless side of the only interface
 * @netdev: the network side of the only interface
 * @scan_work: plays the firmware's "scan complete" event
 * @scan_request: scan in progress; whoever takes it with xchg() completes it
 * @connect_work: plays the firmware's "join complete" event
 * @ssid: requested network
 * @ssid_len: length of @ssid
 * @bssid: requested access point, or zero when any will do
 * @connected: written under the wiphy mutex or by @connect_work
 */
struct toyfmac {
	struct wiphy *wiphy;
	struct wireless_dev wdev;
	struct net_device *netdev;

	struct delayed_work scan_work;
	struct cfg80211_scan_request *scan_request;

	struct delayed_work connect_work;
	u8 ssid[IEEE80211_MAX_SSID_LEN];
	size_t ssid_len;
	u8 bssid[ETH_ALEN];
	bool connected;
};

/* ---- What the radio can do ---------------------------------------------- */

#define TOY_CHAN(num, freq) {			\
	.band = NL80211_BAND_2GHZ,		\
	.hw_value = (num),			\
	.center_freq = (freq),			\
	.max_power = 20,			\
}

/* cfg80211 writes regulatory flags into these tables, so they are not const */
static struct ieee80211_channel toy_channels[] = {
	TOY_CHAN(1, 2412),
	TOY_CHAN(6, 2437),
	TOY_CHAN(11, 2462),
};

static struct ieee80211_rate toy_rates[] = {
	{ .bitrate = 10 }, { .bitrate = 20 }, { .bitrate = 55 },
	{ .bitrate = 110 }, { .bitrate = 60 }, { .bitrate = 120 },
	{ .bitrate = 240 }, { .bitrate = 540 },
};

static struct ieee80211_supported_band toy_band = {
	.band = NL80211_BAND_2GHZ,
	.channels = toy_channels,
	.n_channels = ARRAY_SIZE(toy_channels),
	.bitrates = toy_rates,
	.n_bitrates = ARRAY_SIZE(toy_rates),
};

/* ---- Scan --------------------------------------------------------------- */

/*
 * Tell cfg80211 about the fake BSS, as if a beacon had just been received.
 * Returns a referenced entry (release it with cfg80211_put_bss()), or NULL.
 */
static struct cfg80211_bss *toyfmac_inform_bss(struct toyfmac *toy)
{
	static const u8 ies[] = {
		WLAN_EID_SSID, TOY_SSID_LEN, 't', 'o', 'y', '-', 'a', 'p',
		/* 1, 2, 5.5 and 11 Mb/s; the top bit marks a basic rate */
		WLAN_EID_SUPP_RATES, 4, 0x82, 0x84, 0x8b, 0x96,
		WLAN_EID_DS_PARAMS, 1, TOY_CHANNEL,
	};
	struct cfg80211_inform_bss data = {
		.chan = &toy_channels[1],
		.signal = DBM_TO_MBM(TOY_SIGNAL_DBM),
		.boottime_ns = ktime_get_boottime_ns(),
	};

	return cfg80211_inform_bss_data(toy->wiphy, &data,
					CFG80211_BSS_FTYPE_PRESP, toy_bssid,
					div_u64(data.boottime_ns, NSEC_PER_USEC),
					WLAN_CAPABILITY_ESS, 100,
					ies, sizeof(ies), GFP_KERNEL);
}

static void toyfmac_scan_complete(struct toyfmac *toy, bool aborted)
{
	struct cfg80211_scan_info info = { .aborted = aborted };
	struct cfg80211_scan_request *request;

	/* The request must be completed exactly once, whoever gets here first */
	request = xchg(&toy->scan_request, NULL);
	if (request)
		cfg80211_scan_done(request, &info);
}

static void toyfmac_scan_work(struct work_struct *work)
{
	struct toyfmac *toy = container_of(work, struct toyfmac,
					   scan_work.work);
	struct cfg80211_scan_request *request = toy->scan_request;
	struct cfg80211_bss *bss;
	unsigned int i;

	/* A radio only hears the channels it was asked to visit */
	for (i = 0; request && i < request->n_channels; i++) {
		if (request->channels[i]->hw_value != TOY_CHANNEL)
			continue;
		bss = toyfmac_inform_bss(toy);
		if (bss)
			cfg80211_put_bss(toy->wiphy, bss);
	}
	toyfmac_scan_complete(toy, false);
}

/* .scan and .abort_scan run under the wiphy mutex */
static int toyfmac_scan(struct wiphy *wiphy,
			struct cfg80211_scan_request *request)
{
	struct toyfmac *toy = wiphy_priv(wiphy);

	if (toy->scan_request)
		return -EBUSY;

	toy->scan_request = request;
	schedule_delayed_work(&toy->scan_work, msecs_to_jiffies(scan_ms));
	return 0;
}

static void toyfmac_abort_scan(struct wiphy *wiphy, struct wireless_dev *wdev)
{
	struct toyfmac *toy = wiphy_priv(wiphy);

	/*
	 * Waiting is safe because scan_work never takes the wiphy mutex.
	 * With a wiphy_delayed_work (Linux 6.5), use its own cancel function.
	 */
	cancel_delayed_work_sync(&toy->scan_work);
	toyfmac_scan_complete(toy, true);
}

/* ---- Connection --------------------------------------------------------- */

static void toyfmac_connect_work(struct work_struct *work)
{
	struct toyfmac *toy = container_of(work, struct toyfmac,
					   connect_work.work);
	struct cfg80211_bss *bss = NULL;

	if (toy->ssid_len == TOY_SSID_LEN &&
	    !memcmp(toy->ssid, TOY_SSID, TOY_SSID_LEN) &&
	    (is_zero_ether_addr(toy->bssid) ||
	     ether_addr_equal(toy->bssid, toy_bssid)))
		bss = toyfmac_inform_bss(toy);

	if (!bss) {
		cfg80211_connect_timeout(toy->netdev, NULL, NULL, 0, GFP_KERNEL,
					 NL80211_TIMEOUT_SCAN);
		return;
	}

	/*
	 * Scan entries expire after 30 seconds. Passing the entry that was just
	 * refreshed, with its reference, guarantees that cfg80211 finds it.
	 */
	toy->connected = true;
	cfg80211_connect_bss(toy->netdev, toy_bssid, bss, NULL, 0, NULL, 0,
			     WLAN_STATUS_SUCCESS, GFP_KERNEL,
			     NL80211_TIMEOUT_UNSPECIFIED);
	netif_carrier_on(toy->netdev);
}

static int toyfmac_connect(struct wiphy *wiphy, struct net_device *dev,
			   struct cfg80211_connect_params *sme)
{
	struct toyfmac *toy = wiphy_priv(wiphy);

	if (sme->privacy)
		return -EOPNOTSUPP;	/* open network only */
	if (toy->connected)
		return -EALREADY;

	/* sme belongs to the caller: copy whatever is needed later */
	memcpy(toy->ssid, sme->ssid, sme->ssid_len);
	toy->ssid_len = sme->ssid_len;
	if (sme->bssid)
		ether_addr_copy(toy->bssid, sme->bssid);
	else
		eth_zero_addr(toy->bssid);

	schedule_delayed_work(&toy->connect_work, msecs_to_jiffies(connect_ms));
	return 0;
}

static int toyfmac_disconnect(struct wiphy *wiphy, struct net_device *dev,
			      u16 reason_code)
{
	struct toyfmac *toy = wiphy_priv(wiphy);

	if (cancel_delayed_work_sync(&toy->connect_work))
		cfg80211_connect_timeout(dev, NULL, NULL, 0, GFP_KERNEL,
					 NL80211_TIMEOUT_UNSPECIFIED);

	if (toy->connected) {
		toy->connected = false;
		netif_carrier_off(dev);
		cfg80211_disconnected(dev, reason_code, NULL, 0, true,
				      GFP_KERNEL);
	}
	return 0;
}

/* ---- Statistics --------------------------------------------------------- */

static int toyfmac_fill_station(struct toyfmac *toy, const u8 *mac,
				struct station_info *sinfo)
{
	if (!toy->connected || !ether_addr_equal(mac, toy_bssid))
		return -ENOENT;

	sinfo->signal = TOY_SIGNAL_DBM;		/* dBm here, not mBm */
	sinfo->tx_packets = toy->netdev->stats.tx_packets;
	sinfo->tx_bytes = toy->netdev->stats.tx_bytes;
	sinfo->txrate.legacy = 540;		/* unit: 100 kb/s */
	sinfo->filled = BIT_ULL(NL80211_STA_INFO_SIGNAL) |
			BIT_ULL(NL80211_STA_INFO_TX_PACKETS) |
			BIT_ULL(NL80211_STA_INFO_TX_BYTES) |
			BIT_ULL(NL80211_STA_INFO_TX_BITRATE);
	return 0;
}

/* Linux 7.1 replaced the net_device argument by a wireless_dev */
#if LINUX_VERSION_CODE >= KERNEL_VERSION(7, 1, 0)
#define toy_sta_dev	struct wireless_dev
#else
#define toy_sta_dev	struct net_device
#endif

static int toyfmac_get_station(struct wiphy *wiphy, toy_sta_dev *dev,
			       const u8 *mac, struct station_info *sinfo)
{
	return toyfmac_fill_station(wiphy_priv(wiphy), mac, sinfo);
}

static int toyfmac_dump_station(struct wiphy *wiphy, toy_sta_dev *dev,
				int idx, u8 *mac, struct station_info *sinfo)
{
	if (idx)
		return -ENOENT;		/* ends the dump */

	ether_addr_copy(mac, toy_bssid);
	return toyfmac_fill_station(wiphy_priv(wiphy), mac, sinfo);
}

static const struct cfg80211_ops toyfmac_cfg80211_ops = {
	.scan = toyfmac_scan,
	.abort_scan = toyfmac_abort_scan,
	.connect = toyfmac_connect,
	.disconnect = toyfmac_disconnect,
	.get_station = toyfmac_get_station,
	.dump_station = toyfmac_dump_station,
};

/* ---- Network interface -------------------------------------------------- */

static int toyfmac_open(struct net_device *dev)
{
	return 0;	/* a real driver would start its firmware here */
}

static int toyfmac_stop(struct net_device *dev)
{
	struct toyfmac *toy = wiphy_priv(dev->ieee80211_ptr->wiphy);

	/*
	 * cfg80211 has already called .disconnect (NETDEV_GOING_DOWN). The scan
	 * is ours to finish: at NETDEV_DOWN, cfg80211 frees the request.
	 */
	cancel_delayed_work_sync(&toy->connect_work);
	cancel_delayed_work_sync(&toy->scan_work);
	toyfmac_scan_complete(toy, true);
	return 0;
}

/* A FullMAC driver receives Ethernet frames: firmware builds the 802.11 ones */
static netdev_tx_t toyfmac_start_xmit(struct sk_buff *skb,
				      struct net_device *dev)
{
	dev->stats.tx_packets++;
	dev->stats.tx_bytes += skb->len;
	dev_consume_skb_any(skb);	/* "sent"; the fake AP never answers */
	return NETDEV_TX_OK;
}

static const struct net_device_ops toyfmac_netdev_ops = {
	.ndo_open = toyfmac_open,
	.ndo_stop = toyfmac_stop,
	.ndo_start_xmit = toyfmac_start_xmit,
	.ndo_set_mac_address = eth_mac_addr,
	.ndo_validate_addr = eth_validate_addr,
};

/* "ethtool -i": cfg80211 fills in the firmware version and the bus address */
static const struct ethtool_ops toyfmac_ethtool_ops = {
	.get_drvinfo = cfg80211_get_drvinfo,
};

/* ---- Registration ------------------------------------------------------- */

static struct platform_device *toyfmac_pdev;

static int __init toyfmac_init(void)
{
	struct platform_device *pdev;
	struct net_device *dev;
	struct toyfmac *toy;
	struct wiphy *wiphy;
	int err;

	/* The parent device: cfg80211_get_drvinfo() dereferences wiphy_dev() */
	pdev = platform_device_register_simple(KBUILD_MODNAME,
					       PLATFORM_DEVID_NONE, NULL, 0);
	if (IS_ERR(pdev))
		return PTR_ERR(pdev);

	wiphy = wiphy_new(&toyfmac_cfg80211_ops, sizeof(*toy));
	if (!wiphy) {
		err = -ENOMEM;
		goto err_pdev;
	}
	toy = wiphy_priv(wiphy);
	toy->wiphy = wiphy;
	INIT_DELAYED_WORK(&toy->scan_work, toyfmac_scan_work);
	INIT_DELAYED_WORK(&toy->connect_work, toyfmac_connect_work);

	set_wiphy_dev(wiphy, &pdev->dev);
	wiphy->interface_modes = BIT(NL80211_IFTYPE_STATION);
	wiphy->bands[NL80211_BAND_2GHZ] = &toy_band;
	wiphy->signal_type = CFG80211_SIGNAL_TYPE_MBM;
	wiphy->max_scan_ssids = 1;
	strscpy(wiphy->fw_version, "toy-1.0", sizeof(wiphy->fw_version));
	eth_random_addr(wiphy->perm_addr);

	err = wiphy_register(wiphy);
	if (err)
		goto err_wiphy;

	dev = alloc_netdev(0, "toy%d", NET_NAME_ENUM, ether_setup);
	if (!dev) {
		err = -ENOMEM;
		goto err_unregister;
	}
	toy->netdev = dev;
	toy->wdev.wiphy = wiphy;
	toy->wdev.netdev = dev;
	toy->wdev.iftype = NL80211_IFTYPE_STATION;
	dev->ieee80211_ptr = &toy->wdev;
	dev->netdev_ops = &toyfmac_netdev_ops;
	dev->ethtool_ops = &toyfmac_ethtool_ops;
	SET_NETDEV_DEV(dev, wiphy_dev(wiphy));
	eth_hw_addr_set(dev, wiphy->perm_addr);
	netif_carrier_off(dev);

	/* The interface is visible, and usable, as soon as this returns */
	err = register_netdev(dev);
	if (err)
		goto err_netdev;

	platform_set_drvdata(pdev, toy);
	toyfmac_pdev = pdev;
	return 0;

err_netdev:
	free_netdev(dev);
err_unregister:
	wiphy_unregister(wiphy);
err_wiphy:
	wiphy_free(wiphy);
err_pdev:
	platform_device_unregister(pdev);
	return err;
}

static void __exit toyfmac_exit(void)
{
	struct toyfmac *toy = platform_get_drvdata(toyfmac_pdev);
	struct wiphy *wiphy = toy->wiphy;

	/* Closes the interface, hence .disconnect and .ndo_stop, then removes it */
	unregister_netdev(toy->netdev);
	wiphy_unregister(wiphy);
	free_netdev(toy->netdev);
	wiphy_free(wiphy);		/* frees toy, and the wdev inside it */
	platform_device_unregister(toyfmac_pdev);
}

module_init(toyfmac_init);
module_exit(toyfmac_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("The Linux Wi-Fi Stack course");
MODULE_DESCRIPTION("Toy cfg80211 FullMAC driver with one fake access point");
