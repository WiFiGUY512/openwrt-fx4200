# Native port (mainline Linux 6.18, OpenWrt main)

Made and checked on a PC. **Nothing in this folder has run on the unit.** Start with
`../docs/upstream-plan.md`.

| Path | What |
|---|---|
| `UPSTREAM.md` | The rules the work follows so that Linux and OpenWrt can take it |
| `GAPS.md` | What mainline has and lacks for this chip and board, risks found, the two big driver jobs |
| `FIRST-BOOT.md` | The first-boot test kit and plan |
| `patches/` | Kernel patches for 6.18 with `SERIES.md` (order, subject, what is open for each) |
| `patches/withdrawn/` | Two patches that were taken back, with the reason in `SERIES.md` |
| `sdx75-inseego-fx4200.dts` | The board file. It starts from mainline's `sdx75-idp` board file, so it keeps that file's licence line and copyright |
| `board/board-own-parts.dts` | The parts of the board file that are our own writing, as the generator takes them |
| `boot/init` | The RAM disk's init script for the first-boot test |
| `openwrt/` | Draft target `qualcommmdm`, packages, changes to OpenWrt's own files, a config seed. See `openwrt/README.md` |

## What was left out, and why

- **Upstream backports.** The work tree carries three upstream Linux changes as backports for 6.18. They are
  other people's patches, and our copies do not carry the original author lines, so they are not included.
  Take them from kernel.org:
  - `firmware: qcom: scm: Register gunyah watchdog device`: commit
    `07b9712339e3ce1d183adef996c0f317adc9848d`;
  - `watchdog: Add driver for Gunyah Watchdog`: commit `ca316e145c35d59bf1c0b48ff4e38091e19b80a8`, with the
    later fix `f0dfc756bb46235068279755249131c2a7130111` (re-enable on resume);
  - the clock handling fix of the XPCS platform driver, as in Linux 7.4. Its commit id was not written down.

  In the OpenWrt target they would sit in `patches-6.18/` as `0100` to `0102`. The series files here refer to
  them by those numbers.
- **Vendor device tree material.** Excerpts of the unit's own device tree and register lists read from it
  were used to generate and to verify the patches. They are the vendor's text and are not included. The values
  that ended up in the patches are facts about the hardware.
- **Superseded patch copies** under older file names.
- **The generator and check scripts.** These documents name many scripts as `wsl/<name>.py` or `wsl/<name>.sh`,
  and files under `build/`, `out/` and `backup/`. Those paths are in the private work tree. The scripts are the
  owner's own and may follow later; they were not reviewed for this first publication. The patches here are
  their output.
- The boot image packing and signing scripts are in `../build/` (`mkboot.py`, `signboot.py`); the signing key
  is not. The format and the signature are described in `../docs/boot-and-slots.md`.

## Sign-off

No patch here carries a sign-off tag, on purpose. See "Who signs" in `UPSTREAM.md`.
