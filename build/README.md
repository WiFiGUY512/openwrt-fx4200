# Build scripts

The scripts that built the pieces of the running system, cleaned of build-host paths. `../docs/building.md`
explains every step and every odd parameter. Read that first.

These are copies of working scripts, not a build system. They were run on one PC (Ubuntu 24.04 under WSL,
16 cores) against one unit. **The cleaned copies have not been run**, with one exception: `mlfirst.sh` was run from this repository's files
in a scratch folder on 2026-12-26 (`docs/building.md` 7.3), and `compose.sh` was run as far as its stop for
missing overlay files. Only paths were changed (see "What was
changed" below). Expect to adjust them.

Nothing here writes to a router. Every script works on the PC only.

## The work folder they expect

The scripts were written for a private work folder, not for this repository's layout. `$W` is that folder.
Each script takes `W` from the environment, or else uses the parent of the folder the script sits in.
The simplest way to run them: make a work folder, copy things into the places below, and set `W`.

| Path under `$W` | What the scripts expect there | Where it is in this repository |
|---|---|---|
| `wsl/` | These scripts (some call each other as `$W/wsl/<name>`) | `build/` |
| `owrt/files/` | The image overlay | `src/files/` |
| `patches/` | Our kernel and driver diffs (`k5.sh` writes its diff here) | `src/patches-vendor-kernel/` |
| `native/` | Native patches, board file, first-boot init | `native/` |
| `build/` | **Output** of the scripts: kernel images, modules, bundles, root images | not here (made by the scripts) |
| `keys/` | Optional Wi-Fi key file read by `compose.sh` | not here, on purpose |

Copy the folders, do not link them: `compose.sh` copies the overlay with `cp -r`, which copies a link as a
link. Note the name clash: in the work folder `build/` holds results, in this repository `build/` holds
the scripts.

Everything else lives in `~/fx4200/` on the build machine (kernel source, compiler, output trees, image
builders, the unpacked stock root file system). `../docs/building.md` lists that folder's contents.

## The scripts, in the order to run them

| # | Script | What it does | Needs first |
|---|---|---|---|
| 1 | `build.sh` | Kernel build 1: Qualcomm msm-5.15 at 5.15.153 with the stock configuration and five changes | Source, compiler and the stock configuration in place (by hand, see the document) |
| 2 | `build2.sh` | Kernel build 2: adds `SPI_SPIDEV`, compares symbol versions with build 1 | 1 |
| 3 | `k3.sh` | Kernel build 3: cfg80211 and mac80211 become modules, in a second output tree | 2 |
| 4 | `k5.sh` | Kernel build 5: the SMMU change for PCI devices only | 3, and a pristine copy of one source file (see the document, section 2.8) |
| 5 | `mmic.sh` | `michael_mic.ko` for the open Wi-Fi stack, as an outside module | 3 |
| 6 | `vxlan.sh` | `vxlan.ko` as an outside module (optional) | 2 |
| 7 | `mkboot.py` | Puts a kernel (and optionally a device tree blob) into a copy of the stock boot image | A kernel `Image`, your saved stock boot image |
| 8 | `signboot.py` | Signs a boot image, optionally adds kernel command line words | 7, `FX_BOOT_KEY` set to your key file |
| 9 | `bpget.sh` | Fetches and unpacks the backports releases | |
| 10 | `bpfix16.sh` | Adapts backports 6.16 to the 5.15 kernel: every compile shim and fix | 9 |
| 11 | `bp.sh 6.16` | Builds cfg80211, mac80211, compat and ath12k as modules. **Give the version: the default is not 6.16** | 3, 10 |
| 12 | `bpchk16.sh` | Checks the four modules against the kernel: symbols, symbol versions, version string | 11 |
| 13 | `strip16.sh` | Strips debug information into `build/ath12k-6.16/s/` | 11 |
| 14 | `bprepro16.sh` | A rebuild from nothing: unpacks the tarball again and runs 10, 11 and 12. It was run in the work folder; its result was not written down, so take it as a tool, not as a proof | 9, 3 |
| 15 | `fw2split.py` | Unpacks the firmware images out of the open `firmware-2.bin` | The firmware file from linux-firmware |
| 16 | `ib.sh` | Fetches the OpenWrt 23.05.4 image builder | |
| 17 | `compose.sh` | Builds the root file system and the UBIFS image | 16, the stock bundles (not scripted here), 5, 13, 15 |
| 18 | `chkimg.sh` | Checks the composed root against the overlay | 17 |
| 19 | `lint.sh` | shellcheck over the overlay's scripts | |
| 20 | `ib24.sh` | Fetches the OpenWrt 24.10 image builder | |
| 21 | `compose24.sh` | The same image on a 24.10 userland. Built, never booted | 20, and everything 17 needs |
| 21a | `ucode24.py`, `ucode24.wrapper` | OpenWrt 24.10's ucode with twelve modules and their libraries as a private folder beside a 23.05 userland. Tried off the unit only (`../docs/building.md` 4.6) | Internet access to downloads.openwrt.org |
| 22 | `mlget.sh` | Fetches the newest stable Linux and kernel.org's release list | |
| 23 | `ml618.sh` | Native: Linux 6.18 with `native/patches`, the board file, style check | 22 (it reads the release list) |
| 24 | `mlfirst.sh` | Native: the slim first-boot test kernel with its RAM disk, from the first-boot form of the board file. Stops if the tree has no watchdog driver. Never booted | 23 and the upstream backports, 21 (the RAM disk takes BusyBox from the 24.10 root) |
| 25 | `owtarget.sh` | Native: copies the draft OpenWrt target and its packages from `native/openwrt/` into an OpenWrt main tree at `~/fx4200/ow-main` and builds it (`install`, `tools`, `kconfig`, `kernel`, `image`). Never booted | A clone of openwrt.git there; the backports as 0100 to 0102 |

## What was changed in these copies

- The build host's path of the work folder became `$W`, set at the top as described above.
- `signboot.py`: the path of the signing key is no longer fixed. It is read from `FX_BOOT_KEY`. No key is in
  this repository.
- `bprepro16.sh` used the name `W` for the scripts' own folder. That is now `X`, so `W` means the same
  everywhere.
- `chkimg.sh` and `lint.sh` used `W` for the overlay folder. `chkimg.sh` now calls it `F`; `lint.sh` changes
  into `$W/owrt/files` directly.
- One comment in `compose24.sh` that named a person was reworded.
- Nothing else. Comments, options and logic are as they ran.

## What is not here

- The one-off probe scripts (several hundred). They looked at things and built nothing.
- The scripts that pack files out of the stock firmware into bundles (`wifipack.sh`, `modempack.sh`,
  `ipacm.sh`, `slib.sh`, `closure.py`). They are tied to one firmware version and print vendor files while
  they work. `../docs/building.md` lists what each one takes, by path.
- The three driver fix scripts (`scanfix.sh`, `apscan.sh`, `tdfix.sh`). Their results are the diffs 0003,
  0004 and 0005 in `src/patches-vendor-kernel/`.
- The generator scripts for the native patches. The patches in `native/patches/` are their output.
