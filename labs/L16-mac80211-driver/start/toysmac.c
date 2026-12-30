// SPDX-License-Identifier: GPL-2.0
/*
 * toysmac - the smallest useful mac80211 SoftMAC driver.
 *
 * mac80211 runs the 802.11 state machines and the ciphers. The driver only has
 * to move finished 802.11 frames, follow the channel, and send beacons on time.
 * The "air" is a function call: a frame sent by one radio is copied to every
 * other radio that is started and tuned to the same channel.
 *
 * Teaching code for a lab VM. It never touches a real radio.
 *
 * START VERSION: it builds, loads and unloads, but the air is silent.
 * Complete the four gaps marked TODO.
 */
#define pr_fmt(fmt) KBUILD_MODNAME ": " fmt

#include <linux/debugfs.h>
#include <linux/etherdevice.h>
#include <linux/hrtimer.h>
#include <linux/ktime.h>
#include <linux/math64.h>
#include <linux/module.h>
#include <linux/platform_device.h>
#include <linux/skbuff.h>
#include <linux/spinlock.h>
#include <linux/version.h>
#include <net/mac80211.h>

#define CREATE_TRACE_POINTS
#include "toysmac_trace.h"

#define TOY_RADIOS	2
#define TOY_CHANNELS	3
#define TOY_SIGNAL_DBM	(-30)

/**
 * struct toysmac - one virtual radio, the private data of its ieee80211_hw
 * @hw: the device, as mac80211 sees it
 * @pdev: parent device
 * @idx: slot in toysmac_radios
 * @band: band description; per radio, because cfg80211 writes into it
 * @channels: channels of @band
 * @started: between .start and .stop; protected by toysmac_air_lock
 * @chan: current channel, written by .config
 * @beacon_timer: fires at each target beacon transmission time (TBTT)
 * @beacon_interval: period of @beacon_timer
 * @tx_frames: frames sent; the counters are protected by toysmac_air_lock
 * @rx_frames: frames received
 * @beacons: beacons sent
 */
struct toysmac {
	struct ieee80211_hw *hw;
	struct platform_device *pdev;
	int idx;

	struct ieee80211_supported_band band;
	struct ieee80211_channel channels[TOY_CHANNELS];

	bool started;
	struct ieee80211_channel *chan;

	struct hrtimer beacon_timer;
	ktime_t beacon_interval;

	u32 tx_frames;
	u32 rx_frames;
	u32 beacons;
};

/* The medium: who can hear, and the lock that keeps listeners alive */
static struct toysmac *toysmac_radios[TOY_RADIOS];
static DEFINE_SPINLOCK(toysmac_air_lock);

static const struct ieee80211_channel toysmac_channels[TOY_CHANNELS] = {
	{ .band = NL80211_BAND_2GHZ, .hw_value = 1, .center_freq = 2412,
	  .max_power = 20 },
	{ .band = NL80211_BAND_2GHZ, .hw_value = 6, .center_freq = 2437,
	  .max_power = 20 },
	{ .band = NL80211_BAND_2GHZ, .hw_value = 11, .center_freq = 2462,
	  .max_power = 20 },
};

static struct ieee80211_rate toysmac_rates[] = {
	{ .bitrate = 10 },
	{ .bitrate = 20, .flags = IEEE80211_RATE_SHORT_PREAMBLE },
	{ .bitrate = 55, .flags = IEEE80211_RATE_SHORT_PREAMBLE },
	{ .bitrate = 110, .flags = IEEE80211_RATE_SHORT_PREAMBLE },
	{ .bitrate = 60 }, { .bitrate = 90 }, { .bitrate = 120 },
	{ .bitrate = 180 }, { .bitrate = 240 }, { .bitrate = 360 },
	{ .bitrate = 480 }, { .bitrate = 540 },
};

/* ---- The air ------------------------------------------------------------ */

struct toysmac_addr_match {
	const u8 *addr;
	bool found;
};

static void toysmac_match_vif(void *data, u8 *mac, struct ieee80211_vif *vif)
{
	struct toysmac_addr_match *match = data;

	if (ether_addr_equal(match->addr, vif->addr))
		match->found = true;
}

/* Hand one private copy of the frame to a listening radio */
static void toysmac_receive(struct toysmac *rx, const struct sk_buff *skb,
			    const struct ieee80211_rx_status *status)
{
	/*
	 * TODO 1: hand a copy of the frame to mac80211.
	 *
	 * - Copy it with skb_copy() and GFP_ATOMIC: a spinlock is held. A failed
	 *   allocation is just a lost frame.
	 * - Remove routing and firewall state with skb_scrub_packet(copy, true).
	 * - Copy *status into the control block, IEEE80211_SKB_RXCB(copy).
	 * - Count it in rx->rx_frames, then call ieee80211_rx_irqsafe().
	 */
}

/* Deliver a frame to all radios on the channel. True if someone would ACK. */
static bool toysmac_air(struct toysmac *tx, struct sk_buff *skb,
			struct ieee80211_channel *chan)
{
	struct ieee80211_tx_info *info = IEEE80211_SKB_CB(skb);
	struct ieee80211_hdr *hdr = (void *)skb->data;
	struct ieee80211_mgmt *mgmt = (void *)skb->data;
	struct toysmac_addr_match match = { .addr = hdr->addr1 };
	struct ieee80211_rx_status status = {
		.flag = RX_FLAG_MACTIME_START,
		.band = chan->band,
		.freq = chan->center_freq,
		.signal = TOY_SIGNAL_DBM,
		.rate_idx = max_t(s8, info->control.rates[0].idx, 0),
		.boottime_ns = ktime_get_boottime_ns(),
	};
	int i;

	/* The hardware inserts the TSF as late as possible */
	status.mactime = div_u64(status.boottime_ns, NSEC_PER_USEC);
	if (ieee80211_is_beacon(hdr->frame_control) ||
	    ieee80211_is_probe_resp(hdr->frame_control))
		mgmt->u.beacon.timestamp = cpu_to_le64(status.mactime);

	spin_lock_bh(&toysmac_air_lock);
	tx->tx_frames++;
	for (i = 0; i < TOY_RADIOS; i++) {
		struct toysmac *rx = toysmac_radios[i];
		struct ieee80211_channel *rx_chan;

		if (!rx || rx == tx || !rx->started)
			continue;
		rx_chan = READ_ONCE(rx->chan);
		if (!rx_chan || rx_chan->center_freq != chan->center_freq)
			continue;

		toysmac_receive(rx, skb, &status);
		ieee80211_iterate_active_interfaces_atomic(rx->hw,
							   IEEE80211_IFACE_ITER_NORMAL,
							   toysmac_match_vif,
							   &match);
	}
	spin_unlock_bh(&toysmac_air_lock);

	trace_toysmac_air(tx->idx, le16_to_cpu(hdr->frame_control),
			  chan->center_freq, skb->len, match.found);
	return match.found;
}

/* ---- Transmit ----------------------------------------------------------- */

/* Called with BH disabled. The frame is complete: header, rate, encryption. */
static void toysmac_tx(struct ieee80211_hw *hw,
		       struct ieee80211_tx_control *control,
		       struct sk_buff *skb)
{
	struct toysmac *toy = hw->priv;
	struct ieee80211_channel *chan = READ_ONCE(toy->chan);

	if (!chan || skb->len < sizeof(struct ieee80211_hdr_3addr)) {
		/* Not kfree_skb(): someone may be waiting for a TX status */
		ieee80211_free_txskb(hw, skb);
		return;
	}

	toysmac_air(toy, skb, chan);

	/*
	 * TODO 2: report the TX status instead of dropping the frame.
	 *
	 * - Keep the return value of toysmac_air(): true means "acknowledged".
	 * - Call ieee80211_tx_info_clear_status(), then set rates[0].count to 1
	 *   and end the list with rates[1].idx = -1.
	 * - Set IEEE80211_TX_STAT_ACK if the frame was acknowledged, or
	 *   IEEE80211_TX_STAT_NOACK_TRANSMITTED if no ACK was expected
	 *   (IEEE80211_TX_CTL_NO_ACK).
	 * - Return the frame with ieee80211_tx_status_irqsafe().
	 */
	ieee80211_free_txskb(hw, skb);
}

/* ---- Beacons ------------------------------------------------------------ */

static void toysmac_beacon_vif(void *data, u8 *mac, struct ieee80211_vif *vif)
{
	struct toysmac *toy = data;
	struct ieee80211_channel *chan = READ_ONCE(toy->chan);

	if (vif->type != NL80211_IFTYPE_AP || !chan)
		return;

	/*
	 * TODO 3: send one beacon.
	 *
	 * - Get it with ieee80211_beacon_get(toy->hw, vif, 0); it may be NULL.
	 * - Put it on the air with toysmac_air(), count it in toy->beacons, free
	 *   it with dev_kfree_skb().
	 * - Then send what ieee80211_get_buffered_bc() returns, until NULL, with
	 *   toysmac_tx(toy->hw, NULL, skb).
	 */
}

/* Soft hrtimer: runs in softirq context, so taking a BH lock is correct */
static enum hrtimer_restart toysmac_beacon(struct hrtimer *timer)
{
	struct toysmac *toy = container_of(timer, struct toysmac, beacon_timer);

	ieee80211_iterate_active_interfaces_atomic(toy->hw,
						   IEEE80211_IFACE_ITER_NORMAL,
						   toysmac_beacon_vif, toy);
	hrtimer_forward_now(timer, toy->beacon_interval);
	return HRTIMER_RESTART;
}

static void toysmac_bss_info_changed(struct ieee80211_hw *hw,
				     struct ieee80211_vif *vif,
				     struct ieee80211_bss_conf *info,
				     u64 changed)
{
	struct toysmac *toy = hw->priv;

	if (vif->type != NL80211_IFTYPE_AP ||
	    !(changed & (BSS_CHANGED_BEACON_ENABLED | BSS_CHANGED_BEACON_INT)))
		return;

	hrtimer_cancel(&toy->beacon_timer);
	if (!info->enable_beacon || !info->beacon_int)
		return;

	/*
	 * TODO 4: start the beacon timer.
	 *
	 * - Convert info->beacon_int from TU (1024 us) to nanoseconds, and store
	 *   it in toy->beacon_interval.
	 * - A TBTT is a multiple of the interval: compute the next one from
	 *   ktime_get_boottime_ns(), and use div64_u64() for 64-bit divisions.
	 * - Call hrtimer_start() with HRTIMER_MODE_ABS_SOFT.
	 */
}

/* ---- Device control ----------------------------------------------------- */

static int toysmac_start(struct ieee80211_hw *hw)
{
	struct toysmac *toy = hw->priv;

	spin_lock_bh(&toysmac_air_lock);
	toy->started = true;
	spin_unlock_bh(&toysmac_air_lock);
	return 0;
}

/* After .stop returns, no callback of ours may reach mac80211 */
#if LINUX_VERSION_CODE >= KERNEL_VERSION(6, 11, 0)
static void toysmac_stop(struct ieee80211_hw *hw, bool suspend)
#else
static void toysmac_stop(struct ieee80211_hw *hw)
#endif
{
	struct toysmac *toy = hw->priv;

	hrtimer_cancel(&toy->beacon_timer);

	spin_lock_bh(&toysmac_air_lock);
	toy->started = false;
	spin_unlock_bh(&toysmac_air_lock);
}

static int toysmac_add_interface(struct ieee80211_hw *hw,
				 struct ieee80211_vif *vif)
{
	return 0;	/* real hardware: program the MAC address filter */
}

static void toysmac_remove_interface(struct ieee80211_hw *hw,
				     struct ieee80211_vif *vif)
{
}

#if LINUX_VERSION_CODE >= KERNEL_VERSION(6, 17, 0)
static int toysmac_config(struct ieee80211_hw *hw, int radio_idx, u32 changed)
#else
static int toysmac_config(struct ieee80211_hw *hw, u32 changed)
#endif
{
	struct toysmac *toy = hw->priv;

	if (changed & IEEE80211_CONF_CHANGE_CHANNEL)
		WRITE_ONCE(toy->chan, hw->conf.chandef.chan);
	return 0;
}

static void toysmac_configure_filter(struct ieee80211_hw *hw,
				     unsigned int changed_flags,
				     unsigned int *total_flags, u64 multicast)
{
	/* Report what is supported. Passing more frames than asked is legal. */
	*total_flags &= FIF_ALLMULTI | FIF_BCN_PRBRESP_PROMISC | FIF_OTHER_BSS;
}

static u64 toysmac_get_tsf(struct ieee80211_hw *hw, struct ieee80211_vif *vif)
{
	return div_u64(ktime_get_boottime_ns(), NSEC_PER_USEC);
}

static const struct ieee80211_ops toysmac_ops = {
	/* mandatory */
	.tx = toysmac_tx,
	.start = toysmac_start,
	.stop = toysmac_stop,
	.add_interface = toysmac_add_interface,
	.remove_interface = toysmac_remove_interface,
	.config = toysmac_config,
	.configure_filter = toysmac_configure_filter,
#if LINUX_VERSION_CODE >= KERNEL_VERSION(6, 2, 0)
	.wake_tx_queue = ieee80211_handle_wake_tx_queue,
#endif
#if LINUX_VERSION_CODE >= KERNEL_VERSION(6, 9, 0)
	/* one channel at a time: let mac80211 translate contexts to .config */
	.add_chanctx = ieee80211_emulate_add_chanctx,
	.remove_chanctx = ieee80211_emulate_remove_chanctx,
	.change_chanctx = ieee80211_emulate_change_chanctx,
	.switch_vif_chanctx = ieee80211_emulate_switch_vif_chanctx,
#endif
	/* needed by an access point */
	.bss_info_changed = toysmac_bss_info_changed,
	.get_tsf = toysmac_get_tsf,
	/* no .set_key: every cipher runs in mac80211 software */
};

/* ---- Registration ------------------------------------------------------- */

static struct toysmac *toysmac_create(int idx)
{
	struct ieee80211_hw *hw;
	struct toysmac *toy;
	char name[16];
	int err;

	snprintf(name, sizeof(name), "toysmac%d", idx);
	hw = ieee80211_alloc_hw_nm(sizeof(*toy), &toysmac_ops, name);
	if (!hw)
		return ERR_PTR(-ENOMEM);
	toy = hw->priv;
	toy->hw = hw;
	toy->idx = idx;

	toy->pdev = platform_device_register_simple(KBUILD_MODNAME, idx,
						    NULL, 0);
	if (IS_ERR(toy->pdev)) {
		err = PTR_ERR(toy->pdev);
		goto err_free;
	}
	SET_IEEE80211_DEV(hw, &toy->pdev->dev);

#if LINUX_VERSION_CODE >= KERNEL_VERSION(6, 13, 0)
	hrtimer_setup(&toy->beacon_timer, toysmac_beacon, CLOCK_BOOTTIME,
		      HRTIMER_MODE_ABS_SOFT);
#else
	hrtimer_init(&toy->beacon_timer, CLOCK_BOOTTIME, HRTIMER_MODE_ABS_SOFT);
	toy->beacon_timer.function = toysmac_beacon;
#endif

	memcpy(toy->channels, toysmac_channels, sizeof(toy->channels));
	toy->band.channels = toy->channels;
	toy->band.n_channels = ARRAY_SIZE(toy->channels);
	toy->band.bitrates = toysmac_rates;
	toy->band.n_bitrates = ARRAY_SIZE(toysmac_rates);
	hw->wiphy->bands[NL80211_BAND_2GHZ] = &toy->band;

	hw->wiphy->interface_modes = BIT(NL80211_IFTYPE_STATION) |
				     BIT(NL80211_IFTYPE_AP);
	hw->queues = IEEE80211_NUM_ACS;
	ieee80211_hw_set(hw, SIGNAL_DBM);
	ieee80211_hw_set(hw, SUPPORT_FAST_XMIT);
	ieee80211_hw_set(hw, REPORTS_TX_ACK_STATUS);
	ieee80211_hw_set(hw, HOST_BROADCAST_PS_BUFFERING);
	ieee80211_hw_set(hw, MFP_CAPABLE);

	/* Locally administered: 02:00:00:16:00:0N */
	hw->wiphy->perm_addr[0] = 0x02;
	hw->wiphy->perm_addr[3] = 0x16;
	hw->wiphy->perm_addr[5] = idx + 1;

	/* From here on, every callback can run, even before this returns */
	err = ieee80211_register_hw(hw);
	if (err)
		goto err_pdev;

	/* Debug only. Removed together with the wiphy. */
	debugfs_create_u32("toy_tx_frames", 0444, hw->wiphy->debugfsdir,
			   &toy->tx_frames);
	debugfs_create_u32("toy_rx_frames", 0444, hw->wiphy->debugfsdir,
			   &toy->rx_frames);
	debugfs_create_u32("toy_beacons", 0444, hw->wiphy->debugfsdir,
			   &toy->beacons);
	return toy;

err_pdev:
	platform_device_unregister(toy->pdev);
err_free:
	ieee80211_free_hw(hw);
	return ERR_PTR(err);
}

static void toysmac_destroy(struct toysmac *toy)
{
	struct platform_device *pdev = toy->pdev;

	/* First leave the air: the other radio may be transmitting right now */
	spin_lock_bh(&toysmac_air_lock);
	toysmac_radios[toy->idx] = NULL;
	spin_unlock_bh(&toysmac_air_lock);

	ieee80211_unregister_hw(toy->hw);	/* closes interfaces: .stop */
	ieee80211_free_hw(toy->hw);		/* frees toy */
	platform_device_unregister(pdev);
}

static void toysmac_destroy_all(void)
{
	int i;

	for (i = 0; i < TOY_RADIOS; i++)
		if (toysmac_radios[i])
			toysmac_destroy(toysmac_radios[i]);
}

static int __init toysmac_init(void)
{
	int i;

	for (i = 0; i < TOY_RADIOS; i++) {
		struct toysmac *toy = toysmac_create(i);

		if (IS_ERR(toy)) {
			toysmac_destroy_all();
			return PTR_ERR(toy);
		}
		spin_lock_bh(&toysmac_air_lock);
		toysmac_radios[i] = toy;
		spin_unlock_bh(&toysmac_air_lock);
	}
	return 0;
}

static void __exit toysmac_exit(void)
{
	toysmac_destroy_all();
}

module_init(toysmac_init);
module_exit(toysmac_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("The Linux Wi-Fi Stack course");
MODULE_DESCRIPTION("Toy mac80211 driver: two radios on a simulated medium");
