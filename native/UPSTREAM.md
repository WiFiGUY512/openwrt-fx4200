# Rules for the native port, so that OpenWrt (and Linux) can take it

The owner's requirement (2026-12-25): the port must be done in a way that OpenWrt is likely to accept.
Read from the sources themselves on 2026-12-25: OpenWrt main (commit cf35f8e, 2026-12-20) and Linux 7.4
`Documentation/process/{coding-assistants,generated-content}.rst`. `wsl/owrtmain.sh`, `wsl/owrtlay.sh`.

## What OpenWrt builds on

- Every target on OpenWrt main uses **kernel 6.18** (long-term). The port is written for 6.18 (`build/ml618.sh`);
  7.4 is only used to see what newer kernels already have, to backport.
- There is no target for the SDX modem chips. Nearest in shape: `target/linux/qualcommbe` (aarch64, 6.18):
  `Makefile`, `config-6.18`, `dts/`, `image/`, a subtarget with `base-files/` (board.d network, caldata hotplug,
  bootcount, `lib/upgrade/platform.sh`), `patches-6.18/`.
- An open request for comments (openwrt/openwrt issue 27067, 2026-11-30) proposes a target for the SDX65 and
  asks the maintainers whether a device whose boot loader is locked is acceptable. No answer yet. That answer
  decides for the FX4200 too: follow it, and join that effort instead of opening a second target.

## Kernel code

1. **Upstream first.** A change goes to the Linux lists (linux-arm-msm and the subsystem's list) and into
   OpenWrt's `patches-6.18/` as that same patch: a `git format-patch` mail with From, Subject, a full
   description and sign-off, numbered as OpenWrt does (backports of accepted patches first, pending ones after).
2. **One thing per patch**, in the kernel's order: binding (dt-bindings yaml) -> driver -> SoC `sdx75.dtsi`
   node -> board file. PCIe, the PHYs, IPA, sensors go into `sdx75.dtsi` (status "disabled"), the board file only
   switches them on and adds pins and supplies. (Today's board file still carries the PCIe node itself: to split.)
3. **Names**: new compatibles need their binding entry (`qcom,sdx75-qmp-gen4x2-pcie-phy`, `qcom,pcie-sdx75`,
   `inseego,fx4200` in `arm/qcom.yaml`, vendor prefix `inseego`). Register tables use the kernel's register
   names (QSERDES_..., QPHY_...), not bare numbers: `wsl/genphy.py` output must be converted before sending.
4. **Checks before anything is called ready**: builds without new warnings, `scripts/checkpatch.pl`,
   `make dtbs_check` for the board file, and a boot on the unit. Compile-only work is marked untested.
5. **Own code only.** The third-party port of the sibling chip (named in `GAPS.md`, "Prior art") is read to learn what is needed and to cross-check
   values; none of its code goes into a patch unless its author signs it off. No vendor (Qualcomm/Inseego)
   source is copied; register values and addresses are facts taken from the unit's own device tree.
6. **No shortcuts**: no board-specific code inside shared drivers, no changes to
   `head.S`, no private exported functions.

## Who signs

- Linux's rule for coding assistants: an AI agent must not add the sign-off tag. The person who sends a patch
  reviews it, certifies its origin with their own sign-off, and is expected to understand and defend every line. Tool use is to be
  stated openly in the changelog or cover letter (which tool, which parts, how tested). Maintainers may ask for
  more testing or refuse.
- So: patches here carry **no** sign-off tag. They were drafted with an AI coding assistant under the owner's
  direction. The owner reads each one, adds their own sign-off, and sends it under their own name; each description
  says what was measured on the unit and what was not tested. The assistant sends nothing.

## OpenWrt userland

- Nothing proprietary in the image: no Qualcomm or Inseego programs, libraries or kernel modules. Today's port
  runs on Qualcomm's own modem helper programs and vendor modules; the native port needs the open ones instead
  (in-kernel QRTR, `rmtfs`, `tqftpserv`, `pd-mapper`, QMI through libqmi/ModemManager or uqmi).
- Firmware: Wi-Fi from linux-firmware as an OpenWrt package; the modem's firmware stays on the unit's own
  partitions and is loaded from there (as issue 27067 proposes), never shipped.
- Wi-Fi calibration read from the unit's partition by a hotplug script, as `qualcommbe` does.
- Standard pieces only: `board.d` for ports and addresses, LEDs with colour/function names, `sysupgrade` that
  works, real MAC addresses from the unit, an install description anyone can follow, and a way back to stock.
- The device commit: "<target>: add support for Inseego FX4200", with hardware list, MAC address sources,
  install steps, and what does not work yet.

## Open points that can block acceptance

- The locked boot loader (see the request for comments above).
- Display, lights microcontroller, battery/charger: no open drivers yet; not needed for a first submission.
- IPA for this chip does not exist in Linux; without it there is no cellular data. It is the largest piece
  and must be accepted by the IPA maintainer first.

## Changes to OpenWrt's own files (outside the target folder)

Kept one patch per change in `native/openwrt/tree-patches/`; `build/owtarget.sh install` applies them to the
work tree. Each goes to OpenWrt as its own commit, ahead of the target, with its own reasoning, because it
touches things other targets use:

- `0001`: `kmod-qrtr-smd` allowed on this target (one line in `package/kernel/linux/modules/netsupport.mk`).
- `0002`: the Wi-Fi drivers use the kernel's QMI helpers instead of the backports copy (generic kernel hack
  patch, a kernel module package, the mac80211 package). Touches every ath10k/ath11k/ath12k user: the one
  to discuss with the maintainers first. Background and what is proven: `GAPS.md`, cellular section.

## New packages (none of them tied to this one device)

In `native/openwrt/package/`; `build/owtarget.sh install` copies them into the work tree. They have to go into
OpenWrt's main tree, not the packages feed, because a target's device package list may only name main-tree
packages. Each is its own commit, ahead of the target:

- `libs/qrtr` (libqrtr, qrtr-utils) and `utils/tqftpserv`: upstream releases from linux-msm, BSD-3-Clause.
  Useful to every Qualcomm target with a modem or other remote processor, so offer them on their own.
- `utils/qcom-abslot`: own code. `utils/qcom-modem-boot`: own init script.

