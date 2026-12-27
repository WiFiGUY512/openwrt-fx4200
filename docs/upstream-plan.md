# The native port and the plan for upstream

What runs today is OpenWrt userland on Qualcomm's 5.15 vendor kernel with stock modules and helper programs.
That can never be an OpenWrt target. The native port is the other half of the work: a mainline kernel with our
own patches, an OpenWrt target, and open helpers.

**State on 2026-12-26: everything in `native/` was made and checked on a PC. None of it has run on the unit.**

## What exists

| Piece | Where | State |
|---|---|---|
| Kernel patches for Linux 6.18 (the kernel OpenWrt main uses), 0001 to 0026 | `native/patches/`, list and per-patch notes in `native/patches/SERIES.md` | All pass `checkpatch.pl`, the binding check and `dtbs_check`. The drivers compile. Never run |
| Board device tree | `native/sdx75-inseego-fx4200.dts` | Built on mainline's `sdx75-idp`. Passes `dtbs_check` with no message of its own. Never booted |
| Draft OpenWrt target `qualcommmdm`, subtarget `sdx75`, device `inseego_fx4200` | `native/openwrt/target/linux/qualcommmdm/` | A full image builds. Never booted |
| Packages: `libqrtr`, `tqftpserv`, `qcom-abslot`, `qcom-modem-boot`, `qrtr-qmi-tools` | `native/openwrt/package/` | Build. `qcom-abslot` partly proven on hardware (`docs/boot-and-slots.md`) |
| Two changes to OpenWrt's own files | `native/openwrt/tree-patches/` | Apply and build |
| A first-boot test kit (kernel with a RAM disk that writes a report and restarts) | `native/FIRST-BOOT.md`, `native/boot/init` | Prepared, not run |
| What mainline has and lacks for this chip | `native/GAPS.md` | Reference |
| The rules the work follows | `native/UPSTREAM.md` | Reference |

## What the patches cover

- **PCIe**: the chip's three PHYs (one Gen4 two-lane, two Gen3) and three root ports. Needed for Wi-Fi and the
  two 1G LAN chips.
- **Thermal sensors**: the sensor block and 12 zones.
- **Ethernet (the two 2.5G ports)**: the serial PHY's registers and start-up sequences for 1G and 2.5G, a
  firmware call for the interface block that is closed to Linux, XGMAC glue for `dwmac-qcom-ethqos`, a third
  register layout for the Synopsys XPCS platform driver, and the device tree nodes.
- **Cellular data (IPA v6.0)**: registers and resource limits, more than 32 GSI channels (this chip's LAN
  receive endpoint sits on channel 34), endpoint and memory data for the chip, the command formats that
  changed in 6.0, binding and node.
- **Names**: vendor prefix `inseego`, board name `inseego,fx4200` under `qcom,sdx75`.

Withdrawn: two patches that described the chip's own watchdog timer. The unit runs under the Gunyah
hypervisor and uses the hypervisor's watchdog; describing the timer would have taken the working watchdog
away. Mainline has the hypervisor watchdog driver since 7.4; for 6.18 it is carried as a backport.

## What is still missing for a usable native image

In rough order of weight (details in `native/GAPS.md`):

1. A first boot at all. Several questions can only be answered on hardware: which PCIe controller variant is
   right, message interrupts through the IOMMU, whether the board file's memory map holds.
2. IPA 6.0 has never moved a packet on mainline code. It is the largest piece and needs the IPA maintainer's
   agreement before anything else.
3. The modem start on mainline remoteproc with open helpers (`tqftpserv`, in-kernel QRTR) instead of
   Qualcomm's programs. Drafted as `qcom-modem-boot`.
4. A QMI client stack in the image for data (libqmi or uqmi over QRTR), with the data-path setup that
   `docs/cellular.md` describes done against mainline's IPA and rmnet drivers.
5. Real MAC addresses from the unit.
6. `sysupgrade` for the A/B layout (drafted in the target, never run).
7. Drivers for the screen, the light microcontroller and the battery read-out. Not needed for a first
   submission.
8. Wi-Fi on mainline ath12k for this board: the board file, the blank board id, and calibration (see
   `docs/wifi.md`).

## The first-boot plan

`native/FIRST-BOOT.md` has it in full. In short:

1. A test kernel with a small RAM disk that touches no flash, writes a report into the crash-log memory, waits
   two minutes and restarts.
2. It goes into **our own** kernel partition (`boot_b`) for the test, with the stock system as the way back:
   the boot loader tries it up to 7 times, the test kernel never confirms, and the loader returns to the
   confirmed slot, which is stock. The report is read there from `/sys/fs/pstore`, our kernel is written back
   to `boot_b` and slot b is armed again. The stock slot is never written: it is the confirmed slot, and a
   confirmed slot that cannot start leaves the loader nothing to return to.
3. A person must be at the unit: a kernel that hangs can only be ended by pulling adapter and battery.
4. Later steps, each only after the one before: an OpenWrt-built RAM disk image, the two 2.5G MACs, then the
   modem and the data path by hand.

The test image is packed like every image the unit has accepted: the kernel `Image` and the board's device
tree are put into an Android boot image (header version 2) and signed as `docs/boot-and-slots.md` describes,
with `ignore_loglevel`, `panic=5`, `cpuidle.off=1`, `clk_ignore_unused pd_ignore_unused` and `fxhold=120` on
the command line. The two small packing scripts are `build/mkboot.py` and `build/signboot.py`; the format is fully described
in that document.

## Rules for upstream acceptance

From `native/UPSTREAM.md`:

- **Kernel 6.18**, because every target on OpenWrt main uses it. A newer tree is only read to see what can be
  backported.
- **Upstream first.** Each kernel change goes to the Linux lists and into OpenWrt's `patches-6.18/` as that
  same patch.
- **One thing per patch**, in the kernel's order: binding, driver, SoC file, board file.
- **Own code only.** No vendor source is copied. Register values and addresses are facts read from the unit's
  own device tree. A third-party port of a sibling device was read to learn what is needed; none of its code
  is used.
- **Checks before "ready"**: no new warnings, `checkpatch.pl`, `dtbs_check`, and a boot on the unit.
  Compile-only work is marked untested.
- **Nothing proprietary in the image.** Wi-Fi firmware from linux-firmware; the modem's firmware stays on the
  unit's own partitions and is loaded from there.
- **Who signs.** The patches were drafted with an AI coding assistant under the owner's direction, and say so.
  They carry no sign-off tag. Linux's rule is that a coding assistant must not add one: the person who sends a
  patch reviews it, certifies it with their own sign-off and must be able to defend every line. The owner
  does that; nothing has been sent.

## Open points that can block acceptance

- **The locked boot loader.** There is an open request for comments on OpenWrt (openwrt/openwrt issue 27067)
  that proposes a target for the SDX65 and asks whether a device with a locked boot loader is acceptable. The
  answer decides for this unit too. The plan is to follow it and to join that effort, not to open a second
  target.
- **The signing key.** Booting an own kernel on this unit depends on the vendor having left Qualcomm's sample
  certificate in the boot loader. Whether an OpenWrt image build may sign with a publicly known sample key,
  or must leave signing to the user, is a question for the maintainers.
- **Installation.** OpenWrt wants an install description anyone can follow and a way back to stock. Today's
  way in depends on a stock firmware weakness (`docs/install.md`).
- **IPA 6.0** must be accepted by its maintainer.
- **A change that touches every ath10k/ath11k/ath12k user** (tree patch 0002: the Wi-Fi drivers use the
  kernel's QMI helpers instead of the backports copy, which the IPA driver package needs). To be
  discussed with the maintainers before anything is sent.

## Things seen in mainline that are not ours to fix here

- `dtbs_check` reports two messages for the USB node of mainline's own `sdx75.dtsi` (interrupt names). A small
  fix someone should send.
- Linux 6.18's XPCS platform driver disables a clock it never enabled; a newer tree has the fix. Carried as a
  backport.

## Patches against the vendor kernel that are upstream candidates

- `src/patches-vendor-kernel/0005`: ath12k, reset the chip before clearing the warm-entry register at power
  down. Found on this unit through its IOMMU; on a host without one the same fault is a silent write into
  freed memory. Its description file is beside it. Not sent.
