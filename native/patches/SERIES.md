# Native patches for Linux 6.18 (the kernel OpenWrt main uses), in the order they apply

State on 2026-12-25: all generated on the PC from the unit's own vendor device tree (`wsl/genphy.py`,
`wsl/gendts.py`, `wsl/genbind.py`), all pass `checkpatch.pl`, the binding check and `dtbs_check`
(`wsl/dtcheck.sh`), the two drivers compile. **None has run on hardware.** 26 patches of our own. The full OpenWrt image builds
with all of them plus three upstream backports (29 in that tree; the backports are named in `../README.md` and
are not in this repository), with the cellular driver as the package kmod-qcom-ipa (needs tree patch 0002,
see GAPS.md). No sign-off tag: the owner reviews,
signs and sends (see ../UPSTREAM.md). Subjects follow each subsystem's own style.

Checked on 2026-12-27: all 26 apply in the order of the table below to an untouched Linux 6.18.68 with
`git apply`, which takes no fuzz, and without whitespace complaints. The target's copies
(`../openwrt/target/linux/qualcommmdm/patches-6.18/`, 0001 to 0026) apply the same way and leave the same 41
files, byte for byte; the three backports then apply on top. That is a check of the files as published, not
a new build.

| File | Subject | What and why | Open before sending, or the script that makes the patch |
|---|---|---|---|
| 0003 | dt-bindings: phy: qcom,sc8280xp-qmp-pcie-phy: Add SDX75 PHYs | Names for the chip's three PCIe PHYs: Gen4 two lanes (5 clocks), Gen3 two lanes and Gen3 one lane (6 clocks, with pipediv2). | none |
| 0001 | phy: qcom: qmp-pcie: Add support for SDX75 PCIe PHYs | Start-up tables for the three PHYs. Gen4x2 has the SM8550 Gen4 PHY's register set with other values and its own block offsets (second-lane PCS at 0x1a00); Gen3x2 is the SAR2130P's with 5 values changed; Gen3x1 is on the "v5" layout. Values are what the vendor device tree programs. | 10 writes still carry a bare offset (8 in Gen4x2, 2 in Gen3x1): names must be found. Not booted. |
| 0004 | dt-bindings: PCI: qcom,pcie-sa8775p: Add SDX75 | The SDX75 controller has exactly the SA8775P binding's clocks, interrupts and resets. Own name, no fallback. | none |
| 0007 | PCI: qcom: Add support for SDX75 | One match line, handled like the SDX55 (cfg_1_9_0: stream-ID table). | Which variant is right must be proven on the unit. |
| 0002 | arm64: dts: qcom: sdx75: Add PCIe controllers and PHYs | Three root ports + PHYs, pins, and the PHYs' pipe clocks as inputs of the clock controller. All disabled. | MSI through the IOMMU (vendor kernel uses a fixed MSI address). Not booted. |
| 0008 | dt-bindings: thermal: qcom-tsens: Add SDX75 | Name for the sensor block. | none |
| 0010 | arm64: dts: qcom: sdx75: Add TSENS and thermal zones | 12 sensors, zones named as the vendor tree, trips 125 °C / 135 °C as there. | Not booted. |
| 0005 | dt-bindings: vendor-prefixes: Add Inseego | "inseego". | none |
| 0006 | dt-bindings: arm: qcom: Add Inseego Wavemaker FX4200 | Board name `inseego,fx4200` under `qcom,sdx75`. | none |
| 0012 | phy: qcom: qmp: Add the registers of the SDX75 SGMII PHY | 14 register names the Ethernet serial PHY's start-up needs (v6 PLL/TX/RX blocks, SGMII PCS). | `wsl/sgmiipatch.py` |
| 0013 | dt-bindings: phy: qcom,sa8775p-dwmac-sgmii-phy: Add SDX75 | Compatible `qcom,sdx75-dwmac-sgmii-phy`, no fallback; clock provider there (`#clock-cells`, `clock-output-names`). | `wsl/sgmiipatch.py` |
| 0014 | phy: qcom: sgmii-eth: Add support for SDX75 | Per-chip data; the 1G and 2.5G sequences (94 writes each, equal to the vendor's: `wsl/sgmiiverify.py`). Registers the PHY's four clocks, which the chip's clock controller takes as inputs. Its user is 0020. | `wsl/sgmiipatch.py` |
| 0015 | firmware: qcom: scm: Add a call to configure the Ethernet I/O macro | `qcom_scm_ethqos_configure()`: the wrapper's interface block is closed to Linux on this chip. Mode numbers are the firmware's (SGMII 4, 2500BASE-X 22). Its user is 0016. | `wsl/scmpatch.py` |
| 0016 | net: stmmac: dwmac-qcom-ethqos: Add support for SDX75 | `qcom,sdx75-ethqos`: XGMAC core, interface block set by the firmware (never read or written), six interface clocks, in-band left to the XPCS. Binding: 0019, nodes: 0020. | `wsl/gluepatch.py` |
| 0017 | dt-bindings: net: pcs: snps,dw-xpcs: Add Qualcomm SDX75 | `qcom,sdx75-xpcs`: the wrapper maps the XPCS registers in a layout of its own. | `wsl/xpcspatch.py` |
| 0018 | net: pcs: xpcs-plat: Add the CSR layout of the Qualcomm SDX75 | Third access method beside direct and indirect: one register per 32-bit word, five blocks. Checked against the vendor's register list (`wsl/xpcsverify.py`). | `wsl/xpcspatch.py` |
| (backport 0102, not in this repository) | net: pcs: xpcs-plat: fix the CSR clock handling | Not ours: the clock handling of Linux 7.4's driver. 6.18 disables a clock it never enabled. Upstream commit to be named. | `wsl/xpcspatch.py` (third argument: the newer tree) |
| 0019 | dt-bindings: net: qcom,ethqos: Add SDX75 | `qcom,sdx75-ethqos`: ten clocks, `pcs-handle` and `phys` required. Sits before 0016 in the series. | `wsl/ethdts.py` |
| 0020 | arm64: dts: qcom: sdx75: Add Ethernet | Two MACs, two XPCS, two SGMII PHYs; the PHYs' clocks wired into the clock controller. | `wsl/ethdts.py` |
| 0021 | net: ipa: Add IPA v6.0 registers and resource limits | First part of the cellular data path: version, register file, channel layer on 5.0's registers (same hardware addresses), by-group resource limits. Its user is 0023. Checked against Qualcomm's table (`wsl/ipa60verify.py`). | `wsl/ipa60.py` |
| 0022-1, -2, -3 | net: ipa: Set up the GSI rings before the interrupts; Support more than 32 GSI channels; Raise the channel and endpoint limits | Channel-control interrupt masks per 32 channels (the register block repeats every 0x24 on 5.0+ hardware), limits raised: 36 channels, 50 endpoints. Needed because this chip's LAN receive endpoint is 46 on channel 34. Older hardware stays at 32 channels. Compiles W=1, checkpatch clean; never run. | `wsl/gsi64.py` (after `wsl/ipa60.py`; `wsl/ipa60build.sh` runs both) | Split in three on review (12-25): rings before interrupts; more than 32 channels; raise the limits (and the 64-bit filter mask). The tree compiles W=1 after each part alone (`wsl/gsi64parts.sh`).
| 0023 | net: ipa: Add IPA v6.0 data for the SDX75 | `data/ipa_data-v6.0.c` and the compatible `qcom,sdx75-ipa`. Made from mainline's 5.5 file with Qualcomm's `[IPA_6_0]` endpoint rows, resource limits and memory layout (25 regions; 16 modem routes). Clock rate and bus rates are still 5.5's. Compiles W=1, checkpatch clean; never run. | `wsl/ipadata60.py` (run by `wsl/ipa60build.sh`; its notes land in `/tmp/ipadata60.log`) |
| 0024 | dt-bindings: net: qcom,ipa: Add SDX75 | One compatible, `qcom,sdx75-ipa`. | `wsl/ipadts.py` |
| 0025 | arm64: dts: qcom: sdx75: Add IPA | The node, disabled: registers 0x3f14000, shared memory 0x3f40000, channel registers 0x3e04000; SPI 314/308; stream 0x420; the modem's state lines that the chip file already has. Schema check clean with the node enabled in a scratch copy (`wsl/ipanodecheck.sh`). | `wsl/ipadts.py` (after `wsl/ethdts.py`; `wsl/dtcheck.sh` runs it) |
| 0026 | net: ipa: Add IPA v6.0 immediate command formats | Local addresses in 8-byte units for table and header init; 20-bit local address and moved direction flag for DMA_SHARED_MEM. Found by review; belongs before 0023 when the series is ordered for sending. | `wsl/ipacmd60.py` (run by `wsl/ipa60build.sh`) |
| (board) | arm64: dts: qcom: Add Inseego Wavemaker FX4200 | `../sdx75-inseego-fx4200.dts`, generated by `wsl/genboard.py` from mainline's sdx75-idp: stands alone (no PM7550BA, no SD slot, the unit's flash layout and reserved pins, power-rail limits checked equal to the unit's own tree), three PCIe ports on, Wi-Fi supply switch, crash-log memory. Passes dtbs_check with no message of its own. | Not booted (`../FIRST-BOOT.md`). |

## Two numberings

The files here keep the number each patch got when it was written; this file and the notes (`../GAPS.md`) use
those numbers. The OpenWrt target (`../openwrt/target/linux/qualcommmdm/patches-6.18/`) holds the same 26
patches in mail format, numbered 0001 to 0026 in the order they apply. Numbers 0009 and 0011 are the two
withdrawn patches (below); 0022 is three patches.

| Here | In the target | | Here | In the target |
|---|---|---|---|---|
| 0003 | 0001 | | 0017 | 0014 |
| 0001 | 0002 | | 0018 | 0015 |
| 0004 | 0003 | | 0020 | 0016 |
| 0007 | 0004 | | 0024 | 0017 |
| 0002 | 0005 | | 0021 | 0018 |
| 0008 | 0006 | | 0026 | 0019 |
| 0010 | 0007 | | 0022-1 | 0020 |
| 0012 | 0008 | | 0022-2 | 0021 |
| 0013 | 0009 | | 0022-3 | 0022 |
| 0014 | 0010 | | 0023 | 0023 |
| 0015 | 0011 | | 0025 | 0024 |
| 0019 | 0012 | | 0005 | 0025 |
| 0016 | 0013 | | 0006 | 0026 |

## Withdrawn (2026-12-25): 0009 and 0011, the chip's own watchdog timer
Kept in `withdrawn/`. These chips run under Qualcomm's Gunyah hypervisor; the unit's own kernel uses the
hypervisor's watchdog ("gh-watchdog") and its tree has the timer at 0x17410000 switched off. Mainline has the
matching driver since 7.4 (`drivers/watchdog/gunyah_wdt.c`, registered by the SCM driver when the hypervisor
answers) and it steps aside if the device tree has a `qcom,kpss-wdt` node: describing the timer would have
taken the working watchdog away. For 6.18 the driver is carried as a backport (commit ids in `../README.md`; `wsl/genwdt.py`).

Not ours but seen: `dtbs_check` reports two messages for the USB node of mainline's own `sdx75.dtsi`
(interrupt names `dp_hs_phy_irq`/`dm_hs_phy_irq` expected): a small upstream fix someone should send.

## Against the newer mainline tree (dry run, 2026-12-25, `wsl/applynew.sh`)

The patches are made for 6.18 (OpenWrt's kernel). Maintainers take patches against their current trees, so
before sending each must be regenerated there (the generators take the tree as an argument). A dry run of
each patch alone against the Linux 7.4 tree on the PC: 20 apply (some with offsets), 6 do not:

| Patch | Why it does not apply as it is |
|---|---|
| 0003 (PCIe PHY binding) | the binding's lists changed upstream |
| 0008 (sensor binding) | the compatible list changed upstream |
| 0014 (SGMII PHY driver) | two hunks: the driver changed upstream |
| 0016 (Ethernet glue) | two hunks: the driver changed upstream |
| 0018 (PCS layout) | one hunk: 7.4 already has the clock fix that 6.18 gets as backport 0102 |
| 0023 (cellular data) | needs 0021 first (same Makefile line); not a real conflict |

Also corrected the same day: the Ethernet nodes' bus votes are now in the order current mainline's binding
requires ("cpu-mac", then "mac-mem"); 6.18's binding does not have the property at all, which is the only
reason `dtbs_check` on 6.18 still reports `interconnects` as unexpected.
