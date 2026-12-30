# J. Driver and chip matrix

Read in the Linux 7.3 tree: bus from the registration calls, architecture from `ieee80211_alloc_hw()`, modes from the interface types and flags in the source, status from `MAINTAINERS`. One driver covers many chips, so a feature listed here **may be missing on your chip**: `iw phy` on the real device has the last word.

| Driver | Chips | Bus | Architecture | Highest PHY | AP | Mesh | MLO | Status |
|---|---|---|---|---|---|---|---|---|
| `iwlwifi` | Intel client | PCIe, CNVi | SoftMAC | UHR, partial | yes, limited | no | yes | Supported |
| `ath9k` | Atheros 802.11n | PCIe, USB, SoC | SoftMAC | HT | yes | yes | no | Maintained |
| `ath10k` | QCA98xx, WCN3990 | PCIe, SDIO, SoC | SoftMAC, MLME offloads | VHT | yes | yes | no | Supported |
| `ath11k` | IPQ8074, QCN9074, WCN6855 | PCIe, SoC | SoftMAC, offloads | HE | yes | yes | no | Supported |
| `ath12k` | QCN9274, WCN7850, IPQ5332 | PCIe, SoC | SoftMAC, offloads | EHT | yes | yes | yes | Supported |
| `mt76` | MT76xx, MT79xx | PCIe, USB, SDIO, SoC | SoftMAC, offloads | EHT | yes | yes | `mt7925`, `mt7996` | Maintained |
| `rtw88` | RTL8821C, RTL8822B/C | PCIe, USB, SDIO | SoftMAC | VHT | yes | no | no | Maintained |
| `rtw89` | RTL885x, RTL8922A | PCIe, USB | SoftMAC | EHT | yes | no | yes | Maintained |
| `rtl8xxxu` | Realtek USB | USB | SoftMAC | see `iw phy` | some chips | no | no | Maintained |
| `brcmfmac` | BCM43xx, CYW43xx | SDIO, PCIe, USB | FullMAC | see `iw phy` | yes | no | no | Supported |
| `mwifiex` | Marvell and NXP 88W8xxx | SDIO, PCIe, USB | FullMAC | VHT | yes | no | no | Odd fixes |
| `nxpwifi` | NXP IW61x family | SDIO | FullMAC | HE | yes | no | no | Maintained |
| `wfx` | Silicon Labs WF200 | SDIO, SPI | SoftMAC | HT | yes | no | no | Supported |
| `wlcore` | TI WiLink | SDIO, SPI | SoftMAC | HT | yes | yes | no | Orphan |
| `wilc1000` | Microchip WILC1000 | SDIO, SPI | FullMAC | HT | yes | no | no | Supported |
| `mm81x` | Morse Micro (sub-1 GHz) | SDIO, USB | SoftMAC | S1G | yes | no | no | Supported |
| `rsi` | Redpine RS911x | SDIO, USB | SoftMAC | HT | yes | no | no | Orphan |
| `mac80211_hwsim` | none: simulated | - | SoftMAC | UHR, simulated | yes | yes | yes | Maintained |

## How to read it for a purchase

1. **Status first.** "Orphan" or "Odd fixes" means that you are the maintainer.
2. **Architecture second.** A FullMAC device needs less from the CPU, but its MLME bugs are in a binary that only the supplier can fix.
3. **Firmware license.** Check that `linux-firmware` contains the exact file for your chip, and that its license allows redistribution in your image.
4. **Then features**, on the exact chip and with the kernel you will ship.

Module 16 has the full selection checklist.
