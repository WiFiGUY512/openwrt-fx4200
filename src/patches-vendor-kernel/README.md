# Patches for the vendor kernel path

Our own changes for the system that runs today: Qualcomm's public `msm-5.15` kernel (the commit at 5.15.153)
and the backports 6.16 Wi-Fi stack built against it. They are plain diffs with `a/` and `b/` paths. A `.txt`
file beside a diff is its description. None carries a sign-off tag; see `native/UPSTREAM.md` for why.

| Patch | Applies to | What | State |
|---|---|---|---|
| 0001 qcom-smmu: atomic groups follow `iommu.strict` | msm-5.15, `drivers/iommu` | Lets every "atomic" device group use lazy IOTLB flushing | **Superseded by 0002. Do not use**: it put the NAND controller in lazy mode and the kernel crashed |
| 0002 qcom-smmu: only PCI devices follow `iommu.strict` | msm-5.15 | The same for PCI devices only. With `iommu.strict=0` on the command line, Wi-Fi throughput went from about 130 to about 480 Mbit/s | Runs on the unit (kernel build 5) |
| 0003 ath12k: scan only the radio's own channels | backports 6.16 ath12k | A scan of all channels on one radio of the dual-mac chip crashed the Wi-Fi firmware | Runs on the unit |
| 0004 mac80211: AP scan as OpenWrt does | backports 6.16 mac80211 | Allows a scan on an AP interface (OpenWrt carries the same idea as a patch of its own) | Runs on the unit |
| 0005 ath12k: reset the chip before clearing the warm-entry register on power down | backports 6.16 ath12k; applies in spirit to mainline | Stops the chip writing by DMA into unmapped buffers at unload and shutdown | Runs on the unit: 6 unload and load cycles, Wi-Fi down and up, one restart, no fault. Upstream candidate, not sent |
| 0006 stmmac: no `gpiod_put` without a reset GPIO | msm-5.15 | Removes a WARN at boot on boards with no "snps,reset" pin | Drafted, not built into a kernel yet |
| 0007 conntrack: packet threshold sysctl read-only outside the first namespace | msm-5.15 (Qualcomm's own sysctl) | Removes a WARN each time a network namespace is made | Drafted, not built into a kernel yet |

The other kernel build changes are configuration only: module signature enforcement off, the trusted key list
emptied, the version string set to the stock string, `CONFIG_SPI_SPIDEV=y`, `CONFIG_CFG80211=m` and
`CONFIG_MAC80211=m`. Wanted in the next build: `CONFIG_IPV6_SUBTREES=y`.

The roughly 20 small compile shims that make backports 6.16 build on this 5.15 tree, and the module parameter
`board_id` for ath12k, are not here as patch files. The script that applies them is `build/bpfix16.sh`; `docs/building.md` section 5
explains each one.
