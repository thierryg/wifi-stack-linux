//! wifi-info: list Wi-Fi interfaces and their link/station info over nl80211.
//!
//! Uses the `nl80211` crate (synchronous generic-netlink) to query the kernel
//! for every wireless interface and, for each, its SSID, MAC, frequency and
//! station statistics (signal, bitrate) -- the Rust equivalent of `iw dev` +
//! `iw dev wlan0 link` + `station dump`. Read-only.
//!
//! Run: cargo run --bin wifi-info
use nl80211::Socket;

fn main() {
    let mut socket = match Socket::connect() {
        Ok(s) => s,
        Err(e) => {
            eprintln!("nl80211 connect failed: {e:?}");
            std::process::exit(1);
        }
    };

    let interfaces = match socket.get_interfaces_info() {
        Ok(i) => i,
        Err(e) => {
            eprintln!("get_interfaces_info failed: {e:?}");
            std::process::exit(1);
        }
    };

    if interfaces.is_empty() {
        println!("no Wi-Fi interfaces found");
        return;
    }

    for interface in interfaces {
        let name = interface
            .name
            .as_ref()
            .map(|v| nl80211::parse_string(v))
            .unwrap_or_default();
        let ssid = interface
            .ssid
            .as_ref()
            .map(|v| nl80211::parse_string(v))
            .unwrap_or_else(|| "<not associated>".into());
        let freq = interface
            .frequency
            .as_ref()
            .map(|v| nl80211::parse_u32(v))
            .unwrap_or(0);

        println!("interface {name}  ssid={ssid}  freq={freq} MHz");

        // Per-station stats (signal, bitrate) for the associated BSS.
        if let Some(index) = interface.index.clone() {
            if let Ok(station) = socket.get_station_info(&index) {
                if let Some(ref s) = station.signal {
                    println!("  signal: {} dBm", nl80211::parse_i8(s));
                }
                if let Some(ref r) = station.tx_bitrate {
                    println!("  tx bitrate raw: {:?}", r);
                }
            }
        }
    }
}
