# FX4200 on a mainline kernel: what is there, what is missing

**How to read this file.** It is the work log of the native port, kept in the order things were found
(2026-12-24 to 12-26), and it was not rewritten afterwards. A later entry overrides an earlier one: the first
tables are the first look, and several of their rows are settled further down (the watchdog is one). Words
such as NEXT name what was next at the time of writing. For the state today read `patches/SERIES.md`,
`openwrt/README.md` and `../docs/upstream-plan.md`. Patch numbers are those of `patches/` (SERIES.md has the
table to the OpenWrt target's numbering). Paths that begin with `wsl/`, `out/` and `~/fx4200/` are in the
private work tree (`README.md` here says what was left out and why).

Checked against Linux 7.4 (kernel.org, released 2026-12-20), tree on the PC at `~/fx4200/ml/linux`
(`wsl/mlget.sh`, `wsl/mlgap.sh`, `wsl/mlgap2.sh`). The unit's hardware list comes from the device tree it
boots with (`wsl/dtlist.sh`, `wsl/dthw.py` -> `out/dt/hw-enabled.txt`, 368 enabled nodes).

The SDX72 has no name of its own in mainline. Its sibling SDX75 does (`sdx75.dtsi`, one board: `sdx75-idp`),
and Qualcomm's own tree treats both as one chip ("sdxpinn"). The unit reports itself as
"SDXPINN IDP CPE V2", board-id 0x3020022 0x403, msm-id 0x244/0x262/0x22c/0x261.

## In mainline today (sdx75.dtsi has the node, a driver exists)

CPUs + idle states, clocks (gcc, rpmh), power domains, pin control (tlmm), interrupt controller + PDC,
IOMMU (smmu-500), interconnects, cpufreq (epss), SCM, SMEM, IPCC, AOSS, SPMI bus, QUP serial/I2C/SPI,
GPI DMA, USB 3 (dwc3 + eUSB2 PHY + QMP PHY), NAND controller (`qcom,sdx75-nand`), SDHCI,
the modem processor (`qcom,sdx75-mpss-pas`), PMICs PMK8550 and PMX75 (regulators, GPIO, RTC, power key).

## Missing in mainline's sdx75.dtsi (must be written; ordered by how much the router needs them)

| Block | On the FX4200 | Mainline state | Work |
|---|---|---|---|
| PCIe root ports ×3 | Wi-Fi QCN9274 (pcie0), two RTL8168H LAN chips (pcie1, pcie2) | driver `pcie-qcom` knows sdx55, sm8550, sa8775p; no sdx75 name, no nodes | add nodes + a compatible (sm8550 is the nearest); registers and interrupts are in the stock tree |
| PCIe PHYs | three QMP PHYs | driver knows sdx65 gen4x2, sm8550 gen3x2/gen4x2; no sdx75 tables | PHY init tables from the vendor driver; the hardest PCIe part |
| Ethernet MACs ×2 | the two 2.5G ports (stmmac "ethqos", SGMII/2500BASE-X) | `dwmac-qcom-ethqos` knows sa8775p (same MAC generation, EMAC v4), no sdx75 | nodes + compatible + the SerDes PHY; second hardest |
| IPA | cellular data path (rmnet) | driver has data for IPA v5.0 (sdx65) and v5.5 (sm8550); SDX75 needs its own endpoint table | without IPA the modem has no data path to Linux: the gate for cellular |
| Thermal sensors (tsens) | 1 block | generic v2 driver; no node | small |
| Watchdog | apss wdt | generic driver; no node (first look; settled later: the hypervisor's watchdog is the one that works, see "Risks" below) | small |
| LLCC | cache controller | sm8550 only | optional |
| Second PMIC rail users | Wi-Fi/LAN supplies (fixed regulators on GPIO) | board file | from the stock tree |

## Board facts that differ from the reference board (sdx75-idp)

- PMICs PM7550BA (bus address 7) and PMG1110 (0xa) are in the tree but do NOT answer on this unit
  (every read fails at start; USB still comes up at high speed). The eUSB2 repeater mainline expects inside
  PM7550BA is therefore not there: the board file must not reference it, and what stands in its place is open.
- No SD/eMMC: NAND only.
- Extra parts with no mainline description at all: the front display, the LED microcontroller, the battery
  gauge and charger (pmic-glink on the vendor kernel), the SIM switch.
- Realtek LAN chips run the vendor's out-of-tree `r8168` today; mainline's `r8169` covers the RTL8168H.
- Wi-Fi: `ath12k` in mainline covers the QCN9274 hw2.0; of the patches in `../src/patches-vendor-kernel/`, 0003 to 0005 touch the Wi-Fi stack and only 0005 is a candidate to send (that folder's README says why for each).

## Boot

The unit's boot loader verifies and starts an Android boot image and picks the device tree by msm-id/board-id.
A mainline kernel goes into the same image format in slot b (`boot_b`), with the fallback counter as today.
First target: a kernel that reaches a serial console and USB with a RAM disk. Nothing here has been booted.

## Order of work

1. Build mainline + `native/sdx75-inseego-fx4200.dts` (PC).
2. First boot test on the unit: console, USB network, NAND read-only (`FIRST-BOOT.md`; not done).
3. PCIe (controller + PHY) -> Wi-Fi and LAN ports.
4. Ethernet MACs -> the two 2.5G ports.
5. IPA -> cellular data.
6. Sensors, watchdog, lights, display, battery.

## Reference material on the PC

`native/stock-nodes/` (private work tree, not in this repository: it is the vendor's text): the vendor tree's nodes for the missing blocks (registers, interrupts, clocks, resets,
supplies, pins), cut out with `wsl/dtnode.py`. The three PCIe nodes carry the whole PHY start-up sequence as a
register/value list (`qcom,phy-sequence`): the mainline PHY tables can be written from it, no vendor source needed.

## Prior art: a third-party port of the sibling chip (read 2026-12-25)

A public port for another device with the sibling chip: the GitHub repository `Jack-bin183/Mwrt-Mu5250`
(ZTE U60 Pro: SDX75 + WCN7850, mainline 7.3.9 + OpenWrt 25.12, GPL), created 2026-12-18. It was read as prior
art, with thanks to its author: text files only, nothing from it was run, and none of its code is in the
patches here (`UPSTREAM.md`, rule 5). One 234 KB kernel patch + a board file:

- adds `qcom,pcie-sdx75`, `qcom,sdx75-qmp-gen4x2-pcie-phy`, `qcom,sdx75-ipa` (own `ipa_data-v6.0.c`,
  `ipa_reg-v6.0.c`, large changes to ipa_qmi/gsi), tsens, LLCC, and fixes in gcc, pdc, rpmhpd, smmu, dwc3, sdhci.
- Dry run on our 7.4 tree (`wsl/reftry.sh`): 93 of 100 files apply; the 7 rejects are Wi-Fi/mac80211 and
  designware-host changes we would not take anyway.
- **Checked against this unit (`wsl/refphy.py`):** all 132 register writes of its gen4x2 PCIe PHY tables equal
  the start-up list in the FX4200's own vendor tree for pcie0 (the Wi-Fi port). So that table fits here.
  The FX4200's other two ports (pcie1, pcie2: the LAN chips) use different PHYs with their own lists
  (116 and 93 writes); nobody has written those for mainline: ours to do, from the vendor tree's own sequence lists (not in this repository).
- It changes `arch/arm64/kernel/head.S` (211 lines) and much of IPA: to be read hunk by hunk before anything is
  taken over. For sending upstream, code must be our own or carry its author's sign-off.

## Done so far (PC only, never booted)

- The port is on **Linux 6.18** (`~/fx4200/ml/linux618`, the kernel OpenWrt main uses); 7.4 was the first look.
- `native/patches/` (list and state: `native/patches/SERIES.md`): 11 patches, generated from the unit's own vendor
  tree, each passing checkpatch, the binding check and dtbs_check (`wsl/dtcheck.sh` reruns everything):
  three PCIe PHYs, three PCIe ports, controller name, sensors + zones, vendor and board names (9 patches;
  the chip-timer watchdog was withdrawn: the watchdog here is the hypervisor's; see `native/README.md` for the backports).
- `native/sdx75-inseego-fx4200.dts` switches the three ports on; no schema message of its own.
- The board file is generated (`wsl/genboard.py`) and stands alone; rails equal to the reference board's.
- `build/native/boot-native.img` is packed and signed; how to run it and what it risks: `native/FIRST-BOOT.md`.
- `native/boot/init` + `wsl/mlfirst.sh`: slim test kernel with a RAM disk that reports into the crash-log memory
  and restarts by itself (see below).

## Before a first boot test

- A mainline kernel that HANGS (rather than crashes) is not restarted by anything: the vendor tree has the
  hardware watchdog (0x17410000) switched off, and whether the hypervisor lets Linux use it is unknown. With the
  battery in, a hang means pulling the battery. So first boots only with a person at the unit.
  (Settled later: the hypervisor's own watchdog is the one to use, and its driver is carried as a backport.
  Whether it restarts a hung kernel on this unit is still unproven, so the rule stands.)
- Needs: a boot image in the vendor format (kernel + this dtb), a small RAM disk that brings up USB networking
  and restarts after a set time by itself, written to `boot_b` with k5 kept ready; the fallback counter as today.
- Open: MSI address. The vendor kernel uses 0xa0000000 as the PCIe MSI target behind the IOMMU; mainline picks
  its own. To check at the first PCIe test.
- Next code: the two LAN-port PHYs (pcie1/pcie2), then the 2.5G MACs, then IPA.

## PHY of the Wi-Fi port: same design as the SM8550's Gen4 PHY (`wsl/phycmp.py`, `wsl/phynames.py`)

Same registers in every block as the kernel's `sm8550_qmp_gen4x2` tables; 94 of 128 shared writes carry the same
value, 30 differ (tuning: serdes 19, rx 8, ln_shrd 2, tx 1) and the SDX75 list has 4 more (pcs 3, pcs_misc 1)
plus 4 in the second lane's block. So the kernel's "v6_20" register names apply: 123 of 132 writes have a
name today; 9 need a new `#define` (rx 0xe0; pcs 0x9c 0xa0 0xa4; pcs_misc 0x50; lane-1 block 0x38 0x424 0x428
0x438) whose names must be found, not invented, before the patch is sent.

## Risks found on 2026-12-25 by comparing with Qualcomm's own kernel and the other SDX75 port (facts only)
Each is something mainline does differently from the kernel this chip ships with. None is proven a fault on
our unit yet; each needs the unit to check. Our code for any of them would be written from Qualcomm's GPL
driver and the unit's own tree, not taken from the other port.

| Area | What differs | Effect if it matters |
|---|---|---|
| Watchdog | Under the hypervisor only its own watchdog works. | Handled: chip-timer patches withdrawn, mainline's driver backported. |
| Reserved memory | Modem region and access-control table larger on this unit. | Handled in the board file (`wsl/resmem.py`). |
| Wake-interrupt block (PDC) | Qualcomm's driver also writes a second register area (0x174000f0, "SPI config": edge or level per line); mainline's driver maps nothing there. The other port needed this and a register-layout choice. | Interrupts that arrive through this block (USB cable detect, wake pins) could be missed or stuck. Read 12-25 evening: the register holds one bit per interrupt line, level or edge, and Qualcomm's driver sets it on every type change. Mainline's driver (6.18 and 7.4) never writes it for ANY chip, though 14 chip files in mainline (sm8250, sm8550, sc8280xp, ours...) describe the area and their boards work. So the risk is low; no patch drafted. Check at first boot: a level-type GPIO interrupt (a LAN PHY or a button) fires more than once. First boot: USB may not come up. |
| PCIe power switches | The other port keeps the PCIe switches in "retention" instead of "off". | A PCIe port might not come back after its switch was off. First boot: watch the three links. |
| USB reference clocks | The other port ties two USB clock gates to the crystal clock. | USB PHY could lose its clock when everything else idles. |
| Power domains at idle | The other port asks for a "retention" level for the core rails in sleep. | Only matters once deep idle works: a hang on first idle. First boot runs with idle states as mainline has them: watch for a hang right after start. |
| PCIe message interrupts (MSI) | Qualcomm's kernel gives the controller the fixed address 0xa0000000 for MSIs (in the unit's tree too); mainline derives the address from the port's configuration window. The other port forces 0xa0000000 for this chip. | If devices appear but their interrupts never arrive (LAN chips link up, no traffic; Wi-Fi firmware times out), this is the first thing to try. |
| PCIe controller variant | The other port, working independently, uses the same variant (1.9.0), the same controller name and the same stream IDs as our patches. | Supports our choice; still unproven on our unit. |
| Cache controller (LLCC), cpuidle, IOMMU | Small changes in the other port, not read in detail yet. | Unknown. |

## The two big driver jobs left (state 2026-12-25)
1. **Cellular data path (IPA).** This chip has IPA version 6.0 (`qcom,ipa-hw-ver = 25` = `IPA_HW_v6_0` in the
   vendor kernel's own header). Mainline's IPA driver ends at 5.5. Needed: register description and platform
   data for 6.0 in `drivers/net/ipa/`. Reference for the facts: Qualcomm's own GPL driver, fetched to
   `~/fx4200/ref/dataipa` (CodeLinaro `clo/la/platform/vendor/opensource/dataipa`, branch
   `datasdx-kernel.lnx.3.0.r6-rel`; tables under `[IPA_6_0]` in `ipa_v3/ipa_utils.c`, registers in
   `ipa_v3/ipahal/ipahal_reg.c` and `gsi/gsihal/gsihal_reg.c`). Without it the modem can start but passes no data.
   *Measured on 2026-12-25 (`wsl/ipamap.py`):* Qualcomm's table reproduces mainline's own 5.5 register map
   (45 of 46 registers at the same place), so it can be trusted for 6.0. For the 46 registers mainline uses,
   6.0 differs from 5.5 in four ways only: (a) the per-endpoint registers are 0x100 apart instead of 0x80,
   (b) the interrupt registers moved from 0xc000 to 0x18000, (c) the bit layout of the endpoint "mode"
   register changed, (d) the eight resource-group registers are gone, replaced by a new scheme (one register
   per resource type and group), which needs new code in `ipa_resource.c`, not only a table. The new scheme is the old one turned on its
   side: up to 5.5 a register belongs to a resource type and holds the limits of two groups; in 6.0 a
   register belongs to a group and holds the limits of two types (source side at 0x500 + 0x20 per group,
   destination side at 0x600 + 0x10 per group; `wsl/ipares.sh`). Each limit is 8 bits wide in 6.0 (6 bits in
   5.5), and the "acknowledge entry" resource has its own registers. The endpoint "mode" change is one bit:
   bit 3 means "bearer context enable" in 6.0 (`wsl/ipamode.sh`, `wsl/ipares2.sh`). The channel
   layer (GSI) is the same generation as 5.x. So: a register file close to 5.5's, a platform-data file, and
   the new resource code.
   *Part one DRAFTED 2026-12-25 as patch 0021* (`wsl/ipa60.py`, checks `wsl/ipa60build.sh`): the version
   (`IPA_VERSION_6_0`), `reg/ipa_reg-v6.0.c`, five new register names (`{SRC,DST}_RSRC_TYPE_xx_RSRC_GRP`) and
   the by-group resource code in `ipa_resource.c`. Compiles with extra warnings, checkpatch clean;
   `wsl/ipa60verify.py` compares every offset, stride and the limit fields with Qualcomm's 6.0 table:
   47 checks, no mismatch. Nothing uses it yet. Still to write: the platform-data file (`ipa_data-v6.0.c`:
   endpoints, resource limits, memory regions, interconnects), the compatible and binding
   (`qcom,sdx75-ipa`), the device-tree node, and a read through every `version` test in the driver.
   The channel layer (GSI): Qualcomm's table has 124 of its registers 0x4000 higher for 6.0 than for 5.x
   (`wsl/gsi60.py`), with the same bit fields; but Qualcomm's register base for this chip is 0x4000 LOWER
   (0x3e00000; earlier chips 0x3e04000, which is where mainline's nodes start the "gsi" range). The two
   cancel: the registers are at the same hardware addresses as on IPA 5.x. So no new register file: 6.0
   uses mainline's 5.0 channel registers and the node's "gsi" range starts at 0x3e04000 (`wsl/gsi60gen.py`
   proves that all 51 moved registers mainline uses moved by exactly 0x4000; it once generated a 6.0 file,
   now only reports). A first draft carried a generated `gsi_reg-v6.0.c`: withdrawn the same day.
   NEXT (found 2026-12-25, `out/ipa60-endpoints.txt` from Qualcomm's `[IPA_6_0]` endpoint table): the
   driver's size limits are too small for this chip. The router's own endpoints go up to number 46
   (LAN receive) on channel 34; mainline allows 36 endpoints (`IPA_ENDPOINT_MAX`) and 28 channels and
   event rings (`GSI_CHANNEL_COUNT_MAX`, `GSI_EVT_RING_COUNT_MAX`); Qualcomm's own limits for 6.0 are
   50, 50 and 44. So the data file needs a patch before it that raises the three limits, with a read
   through every bitmap and per-endpoint register that the larger numbers touch.
   The hard part of that (`wsl/ipalim.sh`): mainline's channel layer keeps every channel and event-ring
   mask in ONE 32-bit word and reads only the first of each interrupt register set (`ipa_main.c` even
   refuses to build with more than 32 channels or 31 event rings). The router's LAN receive channel is
   number 34, fixed by the modem firmware's table, so the channel layer must learn masks of more than one
   word (the registers are already arrays: the block of nine channel, event and IEOB interrupt registers
   at 0x90..0xb0 repeats every 0x24 for each further 32 channels, per Qualcomm's table). Event rings are the
   driver's own choice, so those can stay below 32. Endpoints above 32 are already handled (5.0 did that).
   DRAFTED as patch 0022 (`wsl/gsi64.py`): per-word channel-control masks in the four places that used
   one word (enable, disable/mask-all, the handler, the set-up), the channel count now read before the
   interrupt set-up so the code knows how many mask registers exist, limits 36 channels / 50 endpoints.
   Left as it was, on purpose: the modem-channel bitmap (only IPA 4.2 uses it, channels below 32) and
   the inter-EE channel mask (only its first word is cleared at set-up: check on hardware).
   Then: `ipa_data-v6.0.c`, the binding and the node.
   For the data file: the shared-memory layout is NOT 5.5's with new numbers. Qualcomm's `ipa_6_0_mem_part`
   (`out/ipa60-mem.txt`, both tables side by side from `wsl/ipamem.sh`) differs from its 5.5 table in 73
   fields: about 3.6 times the size (ends at 0x11f88, was 0x4fe8), and regions mainline has no name for
   (header extension, connection-tracking table, "SA contexts", an empty filter/route table, peripheral
   statistics). The AP sends this layout to the modem at start, so each region must be right; new
   `ipa_mem_id` entries may be needed. Likely simpler than it looks: the driver only has to describe the
   regions it or the modem's start message uses (mainline's 5.5 file leaves Qualcomm's other 5.5 regions
   out as gaps too), so the first data file can carry the known region kinds at their 6.0 offsets and sizes
   and leave the new ones as gaps. To check per region: offset, size, and the count of guard words before
   it (the gap to the region before, 8 bytes each). That is the next piece of work, then the binding and node.
   DRAFTED as patch 0023 (`wsl/ipadata60.py`). The generator proves what it can against Qualcomm's 5.5
   tables before taking the 6.0 values and prints the rest as notes:
   - destination resource limits and 23 of 25 memory regions of mainline's 5.5 file match Qualcomm's 5.5
     tables exactly, so the same fields' 6.0 values are used; the two AP filter regions and three endpoint
     numbers differ (this Qualcomm tree's 5.5 rows are a later state or another chip), 6.0 values taken as given;
   - 6.0 guard words: three regions have less room before them than 5.5's guard-word count needs
     (modem header 0, modem processing context 1, filter/route statistics 0): counts cut to fit;
   - AP header size 0x5bf is not a multiple of 8: rounded down to 0x5b8;
   - new destination group 7 (IPsec uplink, 27 data sectors) added.
   Clock and bus rates CONFIRMED 12-25: mainline votes the lowest ("SVS2") case, and the unit's SVS2 row is
   exactly what the file carries from 5.5: memory 600,000 average / 1,900,000 peak, config 76,800
   (`out/ipa60-dt.txt`, `qcom,svs2`); core clock 120 MHz is Qualcomm's SVS2 rate for 5.0 and later.
   Whether the modem accepts the layout is only known once it starts. Unit facts for the node: registers at 0x3e00000 (IPA block 0xb0000, GSI
   0x100000, `ipa-cfg-offset` 0x114000), interrupts SPI 314 (IPA) and 308 (GSI), IOMMU stream 0x420,
   imem 0x14688000 + 0x2000, modem shared memory 0xb000 (both as mainline's 5.5 file has them).
   Register ranges for the node, worked out: "ipa-reg" 0x3f14000 (base + `ipa-cfg-offset`), "ipa-shared"
   0x3f40000 (the 6.0 table puts the shared memory 0x2c000 after the registers; it must hold 0x11f88 bytes),
   "gsi" 0x3e04000 + 0xfc000. Every `version` test in the driver was read: all are range tests that 6.0
   takes the 5.5 side of, apart from the resource limits (patch 0021).
   REVIEW of 0021-0025, 2026-12-25 (independent read against Qualcomm's code). FIXED:
   - Blocker: 6.0 changed three command formats and the draft had missed it. Table and header init take the
     local address in units of 8 bytes; DMA_SHARED_MEM has a 20-bit local address, direction flag 4 bits up.
     Without it the chip would have put its tables at 8x the address. Now patch 0026 (`wsl/ipacmd60.py`).
   - The mask of filtering endpoints was built in 32 bits (`ipa_endpoint.c`); 64 now, in 0022.
   - The clamp to 32 channels on older register files now warns, in 0022.
   Read and found right: the setup reorder, the 0x24 stride, the by-group limits, the status layout, the
   endpoint rows, the memory regions against `ipa_mem.c` and the message to the modem.
   LEFT OPEN (hardware or maintainers):
   - AP modem TX sequencer: Qualcomm's 6.0 row uses a type mainline has no name for
     (`..._3RD_PKT_PROCESS_PASS_2ND_UCP_ENCAPS_DRBIP`); the draft keeps 5.5's two-pass type.
   - `ENDP_INIT_PROD_CFG_n` (TX instance, max output size) is never written; reset values. Lower risk than it
     looks: Qualcomm writes the TX instance for every AP receive endpoint from 5.0 on, and mainline's 5.0 and
     5.5 chips already run without that write. Check on the unit (LAN receive = uplink instance, modem
     receive = downlink instance in Qualcomm's 6.0 table).
   - Inter-EE channel interrupt mask is cleared for the first 32 channels only (Qualcomm has per-word ones).
   - `modem_channel_bitmap` is 32 bits; only used for IPA 4.2, but no build check guards it now.
   - FLAVOR_0 may report more endpoints than the new maximum of 50: probe would refuse. Needs the unit.
   - 0022 is split in three now (0022-1 to -3); it still changes the 5.0/5.5 chips' limit: say what was
     tested. The tree compiles after each part alone (`wsl/gsi64parts.sh`).
   - Guard words ("canaries") RECHECKED and changed: they now sit exactly where Qualcomm's driver writes them
     for 6.0 (two before each of 13 regions, none before PDN config, AP v6 filter or the filter/route
     statistics). The first draft had cut two of them to fit the gaps; Qualcomm lets them fall into the tail
     of the region before (modem header, modem proc ctx), and so does the file now. Not representable in
     mainline: the two words before the connection-tracking table and the guard area before the IPsec
     contexts (mainline has no region for either).
   DRAFTED as patches 0024 (binding entry) and 0025 (node, disabled; `wsl/ipadts.py`). The chip file in
   mainline already has the modem's two state lines and the firmware region, so the node is complete.
   Checked against the schema with the node enabled in a scratch copy (`wsl/ipanodecheck.sh`): no message.
   NEXT: the board part (`qcom,gsi-loader = "skip"`:
   the unit's boot loader loads the channel firmware, `qcom,use-xbl-boot`); 
   IN THE OPENWRT SERIES since 12-25 evening (`wsl/genseries.py`; node disabled, so nothing probes):
   OpenWrt's 6.18.68 kernel builds with all 29 patches and, as a test, with `QCOM_IPA=y`.
   An OpenWrt clash had to be solved for that, found and fixed the same evening:
   - `QCOM_IPA` selects the kernel's QMI helpers (`QCOM_QMI_HELPERS`). OpenWrt's Wi-Fi package (mac80211
     backports) ships its OWN copy of those helpers as `kmod-qcom-qmi-helpers`, which ath12k needs. With both,
     the symbols exist twice and the Wi-Fi drivers cannot load. The other Qualcomm targets (qualcommax,
     qualcommbe) never switch on anything that selects the kernel's copy (also not `QCOM_SYSMON` or
     `QCOM_PDR`), so nobody has met this yet.
   - FIX, as OpenWrt did in 2022 for QRTR and MHI (`100-backports-drop-QRTR-and-MHI.patch`):
     `native/openwrt/tree-patches/0002-mac80211-kernel-use-the-kernel-s-qmi-helpers.patch`, made by
     `wsl/qmitree.py`. It (1) gives the kernel option a prompt (generic hack patch 262, like 261 does for
     ARC4), (2) packages the kernel's module as `kmod-qcom-qmi-helpers` (`modules/other.mk`), (3) drops the
     helpers from backports (new `patches/build/101-*`: Kconfig.sources, Makefile.kernel, local-symbols) and
     from `ath.mk`. The backports header stays (the 7.2 drivers use `QMI_SERVICE_ID_WLFW`, which 6.18's
     header lacks; the structures are the same).
   - The driver is a package of the target: `kmod-qcom-ipa` (`target/linux/qualcommmdm/modules.mk`), in the
     device's list.
   - PROVEN BY BUILD, 12-25 ~7:45 PM (`wsl/owimg2.sh`, `wsl/qmisym.sh`): one helper module in the image, the
     kernel's (13 exports); ath12k needs 8 of them and ipa 11, none missing; backports builds no helper.
     Not proven: that ath12k RUNS with the kernel's helper (needs the unit, on the native kernel).
   - To settle with OpenWrt before sending (for the owner to raise; nothing was posted): backports 7.2's encoder is newer than
     6.18's (it converts to little endian), so big-endian boards with ath11k/ath12k PCI cards would lose
     that until the kernel has it; the answer is probably to backport that kernel change alongside.
     Other targets whose own kernel configs name the option are not checked.
   BOARD PART AND MODEM START, drafted 12-25 ~8:30 PM, never run:
   - Board file (`wsl/modemdts.py`, run by `wsl/dtcheck.sh`): `&ipa` on with `qcom,gsi-loader = "skip"`,
     because the unit's own tree says `qcom,use-xbl-boot` (the boot loader has loaded the GSI firmware; the
     volume has no `ipa_fws` file either). mainline's `qcom-sdx65-mtp.dts` does the same. `&remoteproc_mpss`
     now names the unit's own files, `qcom/sdx75/inseego/fx4200/modem.mdt` and `modem_dtb.mdt` (the unit has
     them split, `.mdt` + `.bNN`; the reference board's `.mbn` names were still in our board file and would
     never have been found). Schema check: no message for either node.
   - The kernel does not start the modem by itself on this chip (`auto_boot = false`). New package
     `qcom-modem-boot` (`native/openwrt/package/utils/`): finds the running slot's firmware partition
     ("modem" / "modem_b"), attaches its UBI, mounts volume 0 read-only, binds its `image` directory to
     where the device tree's name points, loads the IPA driver, starts the processor; each failure is one
     plain line in the log. `kmod-qcom-ipa` is no longer loaded at start by itself: the script loads it,
     since the driver must be there before the modem starts.
   - STAGING: the package is built but NOT in the device's package list. Until the modem and the IPA draft
     have run once by hand on the unit, no image starts them on its own (a fault in either at every start
     would cost the 7 trial boots). Add it to `DEVICE_PACKAGES` after that.
   - Removed from the target's kernel configuration (left from the seed target, other chips' parts):
     `QCOM_Q6V5_WCSS_SEC`, `RPMSG_QCOM_GLINK_RPM`, `RPMSG_QCOM_SMD`.
   - THE MODEM'S FILE SERVICE, packaged 12-25 ~9:15 PM, never run. The modem fetches its carrier settings
     (`modem_pr`, `modem_oem` on the firmware volume) and writes files of its own through a file service on
     Linux. The vendor system runs Qualcomm's closed `tftp_server`; the free one is `tqftpserv` (linux-msm,
     BSD-3-Clause), on the `qrtr` library. OpenWrt had neither (main tree and packages feed checked). New:
     `native/openwrt/package/libs/qrtr` (release 1.2: `libqrtr`, `qrtr-utils` with qrtr-lookup / qrtr-cfg;
     the old name-service daemon is not built, the kernel has it) and `package/utils/tqftpserv` (release
     1.3, procd service at start position 25, ahead of the modem at 30). One small patch on tqftpserv
     (`wsl/tqpatch.sh` makes it): build options for its xz and zstd decompressors, which upstream switches
     on by whatever library it finds; both off here. That patch should also be offered to linux-msm.
     `qcom-modem-boot` depends on `tqftpserv`. All three build; the binary links only libqrtr and libc.
     Why it fits without glue: tqftpserv looks for the modem's read-only files beside the firmware the
     remote processor names, which is exactly the directory `qcom-modem-boot` binds.
   - What the modem writes: read on the running unit (read-only look, 12-25): its whole writable store
     holds two files, `server_check.txt` and `server_info.txt`, 8 KB. Nothing worth keeping, so tqftpserv's
     own place (`/var/lib/tqftpserv`, in RAM on OpenWrt) is enough. No `rmtfs` needed (NAND: the modem
     owns its settings store).
   - Still off: `QCOM_SYSMON` (orderly modem shutdown). It would pull the QMI helpers into the kernel
     image while the modem loader is built in; needs the loader as a module first.
   - To ask at review: `.mdt` names in a new board file (reviewers prefer `.mbn`; the files on the unit are
     split and stay on the unit).
   Added the same evening: the modem's transport as packages (`kmod-qrtr-smd`, `kmod-rmnet` in the device's
   list), `RPMSG_QCOM_GLINK_SMEM=y`, the modem loader `QCOM_Q6V5_PAS=y`, and the one change to OpenWrt's own
   files this needs (`native/openwrt/tree-patches/0001-*`: kmod-qrtr-smd allowed on this target;
   `build/owtarget.sh install` applies it).
   FULL IMAGE BUILT with all of this, 12-25 7:02 PM (`wsl/owimg2.sh`, 4m48s): four images, the device tree
   in them has the Ethernet, PCS, SGMII PHY and IPA nodes, and the root file system carries qrtr, qrtr-smd,
   rmnet, ath12k with the backports QMI helpers, and qcom-abslot. Not booted. The first-boot test image
   (`build/native/boot-native.img`, 12:11 PM) is a different file and was not touched.
   Endpoints for the data file (endpoint, channel, TLV count, owner): AP command TX 19/12/20; AP LAN RX
   46/34/9; AP modem TX 2/11/25; AP modem RX 30/1/9; modem command TX 18/1; modem LAN RX 23/4; modem
   TX 17/0; modem RX 27/8; modem DL NLO TX 20/2.
   *A possible fault in mainline itself, found on the way:* mainline's 5.5 register file puts
   `ENDP_ROUTER_CACHE_CFG` at 0x1060; its own 5.0 file and Qualcomm's table for 5.5 both say 0x1070
   (0x1060 is where 6.0 has it). If Qualcomm's table is right, SM8550-class devices write the router cache
   setting to the wrong place. Not provable here (no such device): one for the owner to pass to the
   maintainer as a question, with the two file lines.
2. **The two 2.5G Ethernet ports.** The MAC is a Synopsys XGMAC (`snps,dwxgmac`) with a Synopsys PCS (XPCS) and
   Qualcomm's serial PHY at 0xffa000, speeds 1G/2.5G (SGMII, 2500BASE-X; the vendor driver also has USXGMII).
   Mainline has each piece in general form (stmmac's XGMAC core, the XPCS driver, a Qualcomm serial-PHY driver
   for SA8775P) but its Qualcomm glue (`dwmac-qcom-ethqos.c`) only knows the older GMAC core. Vendor driver for
   the facts: `msm-5.15/drivers/net/ethernet/stmicro/stmmac/dwmac-qcom-{ethqos,serdes,xpcs}.c` (10,000 lines).
   Measured 2026-12-25 (`wsl/ethscope*.sh`, `wsl/serdescmp.py`, and the running unit read-only):
   - Core: XGMAC2, Synopsys ID 0x31, user ID 0x76; Qualcomm wrapper version 4.0.0. mainline's XGMAC core code
     already does 10/100/1000/2500.
   - Port PHYs: Qualcomm QCA8081 (ID 0x004dd101) at MDIO address 0x1c (emac0) and 0x18 (emac1), reset by GPIO;
     the PHY changes between SGMII (up to 1G) and 2500BASE-X by speed. mainline has the driver (`qca808x`).
     The second MDIO answer per bus (address + 1, ID 0x8aa21ac8) is not a second port.
   - XPCS: memory mapped at `xpcs` (0x5100 long), no interrupt in the device tree. mainline has a platform
     driver for a memory-mapped XPCS (`pcs-xpcs-plat.c`) and stmmac takes one through `pcs-handle`.
   - Serial PHY: same block layout and size as mainline's `phy-qcom-sgmii-eth.c` (PLL 0x0, TX 0x400, RX 0x600,
     PCS 0xc00, 0xe10 long), but another register generation inside the PLL block: of the vendor's 94 start-up
     writes per speed only about 40 match mainline's SA8775P tables. So: the same driver with a new
     compatible and two tables of its own (1G and 2.5G), not a new driver.
   - Interface block (`rgmii`, 0x230bf000 on emac0): on this wrapper version the vendor driver does not write
     it; it asks the secure world to (SCM service 6, command 0x0d: block address, speed, interface mode, a
     shared 0x200-byte buffer). The unit's boot log shows the call. mainline has no such call: it is a small
     addition to `qcom_scm.c`. The call is needed: on this version the vendor driver also *reads* the block
     only through a secure "dump" call into a local copy, so the block is closed to Linux.
     Trap found on paper: the "interface mode" argument is the 5.15 kernel's own number for the mode
     (SGMII = 4, 2500BASE-X = 22; the unit's log shows `0x9c4 0x16` when a port comes up at 2.5G). Newer
     kernels number the modes differently (2500BASE-X is 23 in 6.18), so the glue must pass 4 and 22 as
     fixed numbers, never the kernel's enum. The speed argument is the plain speed (10 at start, 1000, 2500).
     The shared buffer holds the wrapper's start values (offset/value pairs, 0x200 bytes).
   - The rest of the vendor glue (8,500 lines) is test loopbacks, debug files, early-IP set-up, a second
     data path for the modem (IOSS), power-saving and virtual-machine hooks: none needed for a working port.
   So the job is: device-tree nodes (MAC, XPCS, serial PHY, MDIO + PHY, clocks, reset GPIOs); two tables in
   the serial-PHY driver; an XGMAC variant in the Qualcomm glue that selects SGMII/2500BASE-X, runs the serial
   PHY and makes the secure call. A few hundred lines, not thousands.
   Done 2026-12-25 (PC only): the serial-PHY part. Three patches in the series (register names, binding,
   driver: `qcom,sdx75-dwmac-sgmii-phy`), made by `wsl/sgmiipatch.py` from the vendor's values, compiled in
   the 6.18 test tree with extra warnings, checkpatch and dt_binding_check clean; `wsl/sgmiiverify.py`
   resolves every name back to an offset and finds both sequences (94 writes each) and the two status
   registers identical to the vendor's, in order. The register generation is v6 (PLL, TX and RX blocks);
   14 register names were missing from mainline's headers and are added by the first patch.
   The secure call is written too (patch 0015, `wsl/scmpatch.py`, compiled and style-checked; no user yet).
   Left, in the order to write them (`wsl/ethscope9.sh` .. `ethscope11.sh` hold the facts):
   1. The serial PHY as a clock source. mainline's clock driver for this chip already has every Ethernet
      clock, and it expects four clocks per MAC *from the serial PHY* as inputs (`DT_EMAC0_SGMIIPHY_RCLK`,
      `_TCLK`, `_MAC_RCLK`, `_MAC_TCLK`; `sdx75.dtsi` passes `<0>` for all eight today). The PHY driver has
      to register them (as the PCIe PHYs register their pipe clock) so the clock muxes can be pointed at them.
      DONE 2026-12-25 in patches 0013/0014: the PHY registers the four clocks under the names the device
      tree gives (`#clock-cells = <1>`, `clock-output-names`); the vendor's device tree has them as 1 kHz
      dummy fixed clocks, so only their presence matters.
   2. The glue (`dwmac-qcom-ethqos.c`): a `qcom,sdx75-ethqos` variant that sets the XGMAC core type, never
      touches the `rgmii` block itself (no reads, no dump, no clock-enable write), calls
      `qcom_scm_ethqos_configure()` with speed and mode 4 or 22 on each link change, sets the serial PHY's
      speed, and leaves the in-band set-up to the XPCS (the code for the older core's built-in PCS does not
      apply). mainline's flow for SA8775P (SGMII up to 1G, 2500BASE-X at 2.5G, serial PHY through the PHY
      framework) is the same flow.
      DRAFTED 2026-12-25 as patch 0016 (`wsl/gluepatch.py`, checks `wsl/gluebuild.sh`): compiles with extra
      warnings, checkpatch clean. It also takes and switches the wrapper's six interface clocks (SGMII, PCS,
      XGXS; RX and TX each). Its binding (`qcom,ethqos.yaml`) goes with step 3.
   3. Device-tree nodes: two MACs (`snps,dwxgmac` + the new compatible), two XPCS nodes (`pcs-handle`), two
      serial PHYs, MDIO with the QCA8081 at 0x1c / 0x18 and its reset GPIO, the clocks with their parents
      (`assigned-clock-parents`), power domains `EMAC0_GDSC` / `EMAC1_GDSC`, the two SGMII supplies.
      DRAFTED 2026-12-25 as patches 0019 (binding) and 0020 (chip file), generator `wsl/ethdts.py`; the board
      parts are in `native/board/board-own-parts.dts` between markers (placed by `wsl/genboard.py`).
      `wsl/dtcheck.sh`: bindings pass, checkpatch clean; dtbs_check's one complaint (`interconnects` on the
      MAC) is a 6.18 artefact that the SA8775P has too, later kernels' binding has the property.
      Both MACs are live on the unit (eth0 = MAC 0 with the QCA8081 at 0x1c, no cable today; eth1 = MAC 1 with
      the QCA8081 at 0x18, the 2.5G port in use), so the board enables both.
      Not known without hardware: MAC 0's stream IDs (vendor: twelve single IDs 0x41-0x46, 0x49-0x4e; ours:
      0x40 mask 0xf), the PHY interrupt pins (vendor polls), one PHY supply where the vendor names two, and
      whether pins 86 / 88 really switch the PHY core supplies on this board (kept on, as the vendor does).
   4. The XPCS register layout. FOUND 2026-12-25: mainline's memory-mapped XPCS driver knows two layouts
      ("direct", "indirect"); Qualcomm's wrapper uses neither: one register per 32-bit word, PCS MMD at
      0x0000 (vendor registers at 0x2000), vendor MMD 1 at 0x3000, vendor MMD 2 at 0x4000 (vendor registers
      at 0x5000). Without this the PCS would read nonsense and the link would never come up.
      DRAFTED as patches 0017 (binding, `qcom,sdx75-xpcs`) and 0018 (driver), generator `wsl/xpcspatch.py`,
      checks `wsl/xpcsbuild.sh`; `wsl/xpcsverify.py` compares the rule with the vendor's register list
      (26 registers, no mismatch). The XPCS ID the vendor expects (0x7996ced0) is the one mainline accepts.
   5. Review, 2026-12-25 (an independent read of patches 0014-0020 and the board file as an upstream
      maintainer would; `wsl/revfix*.py` hold the changes). FIXED:
      - The PCS was never handed to the link layer: stmmac only uses a PCS through the glue's `select_pcs`
        hook, and the Qualcomm glue set none, so the XPCS would have stayed at its reset state. The glue
        now sets the hook (0016).
      - Mainline 6.18's XPCS platform driver disables its register clock at the first runtime suspend
        without ever enabling it (fixed in later mainline). Carried as backport 0102 (text of Linux 7.4);
        the upstream commit still has to be named before anything is sent.
      - A failed firmware call no longer goes on to switch the serial PHY; its result is checked at clock
        enable too. The call lost two parameters nothing used.
      - XPCS: chosen by match data with a PMA identity of its own (`DW_XPCS_PMA_QCOM_SGMII_ID`) instead of
        a compatible-string test and an all-ones ID; the nodes and binding gained `power-domains` (the
        registers sit inside the MAC's power domain); binding has the conditions and an example.
      - MAC binding requires `power-domains`; board: PHY interrupts level-low; fifo properties reordered.
      LEFT OPEN (questions for hardware or for the maintainers, not guesses to code now):
      - The serial PHY's four output clocks are registered with a fixed 125 MHz rate; at 2.5G the real rate
        differs. Only their presence matters to the muxes, but a maintainer will ask. Indices want a
        dt-bindings header.
      - The serial PHY is re-initialised at a speed change under a configured PCS, with no PCS reset after
        (the SA8775P path in mainline does the same). Watch the first 1G <-> 2.5G change on hardware.
      - `interconnects` on the MACs: 6.18's binding lacks them (7.4's has them) and no stmmac code votes.
        The vendor driver votes bandwidth; if MAC access hangs after boot, look here first.
      - Firmware call in the resume path (may sleep in a no-interrupt phase): to test with suspend.
      - The two PHY core rails are 0.7 V and 1.05 V in the vendor tree though both PHYs are QCA8081: measure.
      - PHY addresses 0x1c / 0x18: fine, the core (ID 0x31) is newer than the 2.20 limit for such addresses.
Both need the unit to test; neither blocks the first boot.
