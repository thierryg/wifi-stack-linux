# Wi-Fi and IEEE 802.11 on GNU/Linux

A technical reference for Linux engineers, December 2026 edition (Linux 7.3,
wpa_supplicant/hostapd 2.11, iwd 3.x). A companion to the Bluetooth edition in
the same style: every layer from the radio to the application, built around the
real Linux stack — **cfg80211 / mac80211 / nl80211**, the drivers,
`wpa_supplicant` / `iwd` / `hostapd` and NetworkManager — with diagrams,
sequence diagrams, command lines and compilable code in C, C++23, Rust, Go,
Node.js and Python 3.

Covered: the 802.11 standards and generations (Wi-Fi 1–8), the radio (2.4/5/6
GHz, channels, DFS, regulation), the PHY (OFDM/OFDMA, MIMO, MCS, PPDU formats),
the MAC (frame types, addressing, CSMA/CA, EDCA, aggregation), topologies,
connecting (scan/auth/assoc/roaming), management frames and information
elements, **security from WEP to WPA3/SAE/OWE and the 4-way handshake**, the
Linux wireless stack and **drivers in depth + hardening**, user space, a full
**command-line tool reference with refcards**, monitor mode / radiotap /
injection, **Wi-Fi attacks and intrusion detection**, capture/injection
tooling, debugging, programming, and kernel development.

## Layout

| Path | Contents |
|---|---|
| `docs/wifi-stack-linux.md` | **source of the document** (pandoc Markdown) |
| `docs/wifi-stack-linux.pdf` | generated PDF |
| `docs/build-pdf.sh` | Markdown → PDF pipeline (diagrams, include-code, pandoc, Chrome/WeasyPrint) |
| `docs/style.css` | print stylesheet |
| `docs/diagrams/*.dot` | Graphviz diagrams (stack, frames, topologies, security, IDS) |
| `docs/diagrams/*.seq` | sequence diagrams (connect, EAP, 4-way handshake), rendered by `docs/mkseq.py` |
| `docs/mkillust.py` | radio/PHY illustrations (bands, channels, widths, OFDMA, MIMO, PPDU) |
| `examples/c/` | `nl80211-dump` — list interfaces over nl80211 (libnl) |
| `examples/cpp/` | `wifi-survey` — monitor-mode frame survey (C++23 + libpcap) |
| `examples/rust/` | `wifi-info` — interface/station info over nl80211 (`nl80211` crate) |
| `examples/go/` | `wifi-scan` — link/station info over nl80211 (`mdlayher/wifi`) |
| `examples/nodejs/` | `wifi-scan` — list access points via the NetworkManager D-Bus API |
| `examples/python/` | `wifi-scan` (iw parse), `beacon-sniff` (Scapy), **`wifi-monitor`** (evil-twin/downgrade IDS) |
| `examples/shell/` | **`wifi-recon`**, **`wifi-audit`** (hardening audit), **`wifi-ids`** (monitor-mode IDS) |

## Building the PDF

```sh
make                   # or: docs/build-pdf.sh docs/wifi-stack-linux.md docs/wifi-stack-linux.pdf
```

Requirements: pandoc, Graphviz (`dot`), Python 3, and Google Chrome/Chromium
(or WeasyPrint with `PDF_ENGINE=weasyprint`). The pipeline renders the diagrams,
inlines each `<!-- include-code -->` with the current example file, converts to
self-contained HTML, and prints to PDF.

## Building the examples

```sh
make examples CXX=g++-14     # C (libnl), C++23 (libpcap), Rust, Go — each skipped if its toolchain is missing
make lint                    # shellcheck, Python byte-compile, node --check
```

| Language | Needs |
|---|---|
| C | gcc/clang, `libnl-genl-3-dev` (Debian) / `libnl3-devel` (Fedora) |
| C++23 | GCC 14+ / Clang 18+ (`<print>`), `libpcap-dev` |
| Rust | Rust 1.75+ (`nl80211` crate) |
| Go | Go 1.22+ (`github.com/mdlayher/wifi`) |
| Node.js | Node 18+, `npm install` (dbus-next), a running NetworkManager |
| Python | Python 3.10+; `scapy` for `beacon-sniff.py` |

## Scope and ethics

Chapters 17–19 and the security examples cover monitor mode, injection and the
attack/detection landscape. They are for operating, testing and defending
networks **you own or are authorized to assess**. Capturing or injecting traffic
on networks you do not control is, in most jurisdictions, illegal.

What was verified while writing this edition: all diagrams render; the Rust crate
and the Go module build; Node, Python and all shell scripts pass
`--check`/`py_compile`/`shellcheck`; the PDF builds (59 pp) with every listing
inlined. The C (libnl) and C++23 (libpcap, needs GCC 14+) examples were
syntax-reviewed where the toolchain/headers were not installed on the build host.
