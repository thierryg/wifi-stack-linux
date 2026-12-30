# K. Device tree examples

Checked against the bindings of Linux 7.3 in `Documentation/devicetree/bindings/`. GPIO, regulator, and interrupt numbers are invented: replace them with those of your board. Run `make dt_binding_check` and `make dtbs_check` on your own file.

## SDIO module with a power sequence

Bindings: `mmc/mmc-pwrseq-simple.yaml`, `net/wireless/brcm,bcm4329-fmac.yaml`.

```dts
/ {
	wifi_pwrseq: wifi-pwrseq {
		compatible = "mmc-pwrseq-simple";
		reset-gpios = <&gpio1 12 GPIO_ACTIVE_LOW>;
		clocks = <&clk_32k>;
		clock-names = "ext_clock";
		post-power-on-delay-ms = <200>;
	};
};

&sdhci1 {
	bus-width = <4>;
	non-removable;
	cap-power-off-card;
	keep-power-in-suspend;
	mmc-pwrseq = <&wifi_pwrseq>;
	vmmc-supply = <&reg_wifi_3v3>;
	vqmmc-supply = <&reg_1v8>;
	#address-cells = <1>;
	#size-cells = <0>;
	status = "okay";

	wifi@1 {
		compatible = "brcm,bcm43455-fmac", "brcm,bcm4329-fmac";
		reg = <1>;
		interrupt-parent = <&gpio1>;
		interrupts = <10 IRQ_TYPE_LEVEL_LOW>;
		interrupt-names = "host-wake";
	};
};
```

- `non-removable` removes card detection polling, and makes a missing module an error in the boot log.
- `keep-power-in-suspend` is needed for wake on wireless LAN.
- The out-of-band `host-wake` interrupt lets the host stop the SDIO clock.

## PCIe module

The device is found by enumeration, so the node is needed only for data that PCI does not carry: calibration, MAC address, frequency limits.

```dts
&pcie0 {
	pcie@0 {
		device_type = "pci";
		reg = <0x0 0x0 0x0 0x0 0x0>;
		#address-cells = <3>;
		#size-cells = <2>;
		ranges;

		wifi@0 {
			compatible = "mediatek,mt76";
			reg = <0x0 0x0 0x0 0x0 0x0>;
			nvmem-cells = <&wifi_eeprom>, <&macaddr>;
			nvmem-cell-names = "eeprom", "mac-address";
			ieee80211-freq-limit = <5170000 5835000>;
		};
	};
};
```

Bindings: `net/wireless/mediatek,mt76.yaml`, `net/wireless/ieee80211.yaml`. Frequencies are in kHz.

## Radio integrated in the SoC

An integrated radio is a memory-mapped device whose firmware runs on a remote processor. The node carries registers, a long list of named interrupts, and links to the reserved memory and the remote processor. Start from the example in `net/wireless/qcom,ath11k.yaml` and from an upstream board file of the same SoC. Do not write it from a data sheet.

```dts
wifi: wifi@c000000 {
	compatible = "qcom,ipq8074-wifi";
	reg = <0xc000000 0x2000000>;
	/* 52 named interrupts: see the binding */
	qcom,rproc = <&q6v5_wcss>;
	memory-region = <&q6_region>;
	status = "okay";
};
```

## Properties common to all radios

| Property | Use |
|---|---|
| `ieee80211-freq-limit` | Restrict frequencies because of filters or antennas |
| `mac-address`, `nvmem-cells` | Address from the device's own storage |
| `wakeup-source` | The device can wake the system |

::: pitfall
A frequency limit in the device tree describes the board. It does not replace the regulatory domain (Module 14).
:::
