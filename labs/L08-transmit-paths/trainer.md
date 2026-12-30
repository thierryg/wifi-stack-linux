# L08 trainer notes

**Timing.** 10 minutes for the function names, 10 to count, 5 for the threshold, 10 for the call trees and the discussion.

## Usual failures

- **`ieee80211_xmit_fast` cannot be traced.** It is a static function with one caller, so gcc inlines it. `__ieee80211_xmit_fast()` is not static and does the real work. On another kernel build, check again.
- **Both counters are nonzero.** The learner used `ping`: the reply comes from the other side, and both sides run on the same kernel. That is why `send` is one-way.
- **A few normal-path frames in a fast-path count.** While a Block Ack session is being set up, `ieee80211_xmit_fast()` returns false. `setup.sh` sends 20 pings first to get past that. The check accepts up to 14.
- **The threshold has no effect.** It was set on `phy1`, but the sender is on `phy0`.

## Answers

- **Station to access point.** `mac80211_hwsim` sets `SUPPORTS_PS` but, without MLO, not `SUPPORTS_DYNAMIC_PS`. For a station interface, `ieee80211_check_fast_xmit()` then gives up: mac80211 must be able to look at each frame for its software power-save logic. The access point is not affected. Drivers for real devices that set both flags get the fast path on the station side as well.
- **Fragments.** Not after `setup.sh`: its pings start a Block Ack session, and `ieee80211_tx_prepare()` sets `IEEE80211_TX_CTL_DONTFRAG` for aggregated frames. A capture on `hwsim0` shows 100 full-size frames for 100 datagrams, none with *More Fragments*. The threshold costs the fast path and brings nothing. According to the code, frames sent before the session exists are fragmented.
- **Cost.** Do not derive a performance figure from the time stamps in the call trees: the tracer, KASAN, and lockdep dominate them.
- **When does the fast path decline a frame?** EAPOL frames, frames with an 802.3 length field instead of an EtherType, frames from sockets that request a TX status, and frames sent while a Block Ack session starts.

`start/` writes zeros and fails all seven criteria.
