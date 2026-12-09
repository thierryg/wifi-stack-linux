// wifi-scan.mjs -- list visible Wi-Fi access points via NetworkManager (D-Bus).
//
// NetworkManager exposes the scan results on the system bus, so a high-level
// client needs no netlink code: find the Wi-Fi device, read its AccessPoints,
// and print SSID, BSSID, channel/frequency, signal strength and security
// (open / WEP / WPA2 / WPA3-SAE / 802.1X) derived from the AP flag words.
// Read-only reconnaissance on a host you control.
//
//   node wifi-scan.mjs            # uses the first Wi-Fi device
import dbus from 'dbus-next';

const NM = 'org.freedesktop.NetworkManager';
const bus = dbus.systemBus();

// NM 802.11 security flag bits (subset we report)
const AP_FLAGS_PRIVACY = 0x1;
const WPA_KEY_MGMT_PSK = 0x100;        // RSN/WPA flags: PSK
const WPA_KEY_MGMT_8021X = 0x200;      // enterprise
const RSN_KEY_MGMT_SAE = 0x400;        // WPA3
const RSN_KEY_MGMT_OWE = 0x800;        // enhanced open

function val(v) { return v && v.value !== undefined ? v.value : v; }

async function props(path, iface) {
  const obj = await bus.getProxyObject(NM, path);
  const p = obj.getInterface('org.freedesktop.DBus.Properties');
  const all = await p.GetAll(iface);
  const out = {};
  for (const [k, v] of Object.entries(all)) out[k] = val(v);
  return out;
}

function security(flags, wpa, rsn) {
  if (rsn & RSN_KEY_MGMT_SAE) return 'WPA3-SAE';
  if (rsn & RSN_KEY_MGMT_OWE) return 'OWE';
  if ((rsn | wpa) & WPA_KEY_MGMT_8021X) return '802.1X';
  if (rsn & WPA_KEY_MGMT_PSK) return 'WPA2-PSK';
  if (wpa & WPA_KEY_MGMT_PSK) return 'WPA-PSK';
  if (flags & AP_FLAGS_PRIVACY) return 'WEP';
  return 'open';
}

function freqToChannel(mhz) {
  if (mhz >= 2412 && mhz <= 2484) return mhz === 2484 ? 14 : (mhz - 2407) / 5;
  if (mhz >= 5000 && mhz < 5950) return (mhz - 5000) / 5;
  if (mhz >= 5950) return (mhz - 5950) / 5;
  return '?';
}

async function main() {
  const nm = await props('/org/freedesktop/NetworkManager', NM);
  let wifiDev = null;
  for (const devPath of nm.Devices) {
    const d = await props(devPath, `${NM}.Device`);
    if (Number(d.DeviceType) === 2) { wifiDev = devPath; break; }  // 2 = WIFI
  }
  if (!wifiDev) { console.error('no Wi-Fi device found'); process.exit(1); }

  const wifi = await props(wifiDev, `${NM}.Device.Wireless`);
  console.log(`${'BSSID'.padEnd(17)} ${'CH'.padStart(3)} ${'SIG'.padStart(4)}  ${'SECURITY'.padEnd(10)} SSID`);

  const aps = [];
  for (const apPath of wifi.AccessPoints) {
    const ap = await props(apPath, `${NM}.AccessPoint`);
    const ssid = Buffer.from(ap.Ssid || []).toString('utf8') || '<hidden>';
    aps.push({
      bssid: ap.HwAddress, strength: Number(ap.Strength),
      chan: freqToChannel(Number(ap.Frequency)),
      sec: security(Number(ap.Flags), Number(ap.WpaFlags), Number(ap.RsnFlags)),
      ssid,
    });
  }
  aps.sort((a, b) => b.strength - a.strength);
  for (const a of aps) {
    console.log(`${a.bssid.padEnd(17)} ${String(a.chan).padStart(3)} ${String(a.strength).padStart(3)}%  ${a.sec.padEnd(10)} ${a.ssid}`);
  }
  bus.disconnect();
}

main().catch((e) => { console.error(e.message || e); process.exit(1); });
