// wifi-survey.cpp - a monitor-mode 802.11 frame survey in C++23 with libpcap.
//
// Captures on a monitor interface and tallies frames by 802.11 type/subtype
// (beacons, probe req/resp, deauth, data...), counting distinct BSSIDs and
// flagging a deauthentication rate that suggests an attack. A compact,
// dependency-light alternative to airodump for a quick air survey or a WIDS
// probe. For authorized monitoring of networks you own.
//
// Set up a monitor interface first (see the handbook ch. 17), then:
//   sudo ./wifi-survey mon0 [seconds]
//
// Build: g++ -std=c++23 -O2 -Wall -o wifi-survey wifi-survey.cpp -lpcap
#include <pcap/pcap.h>
#include <chrono>
#include <cstdint>
#include <cstring>
#include <map>
#include <print>
#include <set>
#include <string>

namespace {
std::map<std::string, std::uint64_t> counts;
std::set<std::string> bssids;
std::uint64_t deauths = 0, total = 0;

std::string mac(const std::uint8_t* p) {
    char b[18];
    std::snprintf(b, sizeof b, "%02x:%02x:%02x:%02x:%02x:%02x",
                  p[0], p[1], p[2], p[3], p[4], p[5]);
    return b;
}

// Classify the Frame Control type/subtype.
const char* kind(std::uint8_t fc0) {
    unsigned type = (fc0 >> 2) & 0x3;
    unsigned sub = (fc0 >> 4) & 0xf;
    if (type == 0) switch (sub) {
        case 0x8: return "mgmt/beacon";
        case 0x4: return "mgmt/probe-req";
        case 0x5: return "mgmt/probe-resp";
        case 0x0: return "mgmt/assoc-req";
        case 0xb: return "mgmt/auth";
        case 0xc: return "mgmt/deauth";
        case 0xa: return "mgmt/disassoc";
        default:  return "mgmt/other";
    }
    if (type == 1) return "control";
    if (type == 2) return "data";
    return "other";
}

void on_packet(std::uint8_t*, const pcap_pkthdr* h, const std::uint8_t* bytes) {
    // The capture starts with a radiotap header; its length is bytes[2..3] (LE).
    if (h->caplen < 4) return;
    std::uint16_t rtap_len = bytes[2] | (bytes[3] << 8);
    if (h->caplen < rtap_len + 24u) return;   // need the 802.11 MAC header
    const std::uint8_t* mac80211 = bytes + rtap_len;

    std::uint8_t fc0 = mac80211[0];
    const char* k = kind(fc0);
    ++counts[k];
    ++total;
    if (std::strcmp(k, "mgmt/deauth") == 0 || std::strcmp(k, "mgmt/disassoc") == 0)
        ++deauths;
    if (std::strcmp(k, "mgmt/beacon") == 0)
        bssids.insert(mac(mac80211 + 10));     // Addr2 = BSSID in a beacon
}
}  // namespace

int main(int argc, char** argv) {
    if (argc < 2) {
        std::println(stderr, "usage: {} <monitor-iface> [seconds]", argv[0]);
        return 2;
    }
    const char* iface = argv[1];
    int seconds = argc > 2 ? std::atoi(argv[2]) : 15;

    char err[PCAP_ERRBUF_SIZE];
    pcap_t* h = pcap_open_live(iface, 65535, 1, 200, err);
    if (!h) {
        std::println(stderr, "pcap_open_live({}): {}", iface, err);
        return 1;
    }
    if (pcap_datalink(h) != DLT_IEEE802_11_RADIO)
        std::println(stderr, "warning: {} is not a radiotap monitor interface", iface);

    std::println("# surveying {} for {}s ...", iface, seconds);
    auto end = std::chrono::steady_clock::now() + std::chrono::seconds(seconds);
    while (std::chrono::steady_clock::now() < end)
        pcap_dispatch(h, -1, on_packet, nullptr);
    pcap_close(h);

    std::println("\nframes: {}   distinct BSSIDs (beacons): {}", total, bssids.size());
    for (auto& [k, n] : counts)
        std::println("  {:<16} {}", k, n);
    double rate = seconds ? double(deauths) / seconds : 0;
    std::println("\ndeauth/disassoc: {} ({:.1f}/s){}", deauths, rate,
                 rate > 5 ? "   <= HIGH: possible deauth flood" : "");
    return 0;
}
