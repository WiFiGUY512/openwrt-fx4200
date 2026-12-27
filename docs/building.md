# Building the pieces

How each part of the running system was built, in order, with the commands and parameters that were used and
the reason for each odd one. The scripts named here are in `build/`. `build/README.md` lists them in run
order and explains the work folder they expect (`$W`).

Read this with three things in mind:

- **This is a record, not a build system.** The scripts ran on one PC against one unit. The copies in `build/`
  had their paths cleaned and were not run again (one exception: `mlfirst.sh`, section 7.3).
- **You cannot build a complete image from this repository alone.** The root file system takes kernel modules,
  helper programs and the Wi-Fi board file from your own unit's stock firmware. Those are named here by path
  only.
- Where a step's reason was not written down, this page says "purpose not recorded" instead of guessing.
  Section 10 collects those places. Section 9 collects the steps that were done by hand, with no script.

Nothing on this page writes to a router. Writing the results to the unit is in `install.md`.

## 0. The build machine

- Ubuntu 24.04 under WSL on a 16-core PC. Every `make` runs with `-j16`.
- Everything is built in `~/fx4200/`:

| Path | What |
|---|---|
| `~/fx4200/msm-5.15` | Qualcomm's vendor kernel source |
| `~/fx4200/clang` | The Android clang 14 prebuilt |
| `~/fx4200/out` | Kernel output tree of builds 1 and 2 |
| `~/fx4200/out3` | Kernel output tree of builds 3, 4 and 5 |
| `~/fx4200/bp` | The backports tarballs and trees |
| `~/fx4200/rootfs_b` | The stock root file system of your unit, unpacked |
| `~/fx4200/ib/ib`, `~/fx4200/ib24/ib` | OpenWrt image builders 23.05.4 and 24.10 |
| `~/fx4200/owrt-root`, `owrt-root24` | The composed root trees |
| `~/fx4200/ml` | Mainline kernels and their output trees |

- Packages the scripts install or expect: `libssl-dev`, `libelf-dev`, `lz4` (kernel), the cross tools
  `gcc-aarch64-linux-gnu` and `binutils-aarch64-linux-gnu`, `mtd-utils` (for `mkfs.ubifs`), `zstd`,
  `shellcheck`, `python3`, `openssl`, and the usual OpenWrt image builder needs (`gawk`, `unzip`,
  `libncurses-dev`, `rsync`, `file`, `wget`). `qemu-user-static` is used by one check of the 24.10 root.
- The stock root file system was unpacked with `ubi_reader` (`ubireader_extract_files -k`) from a saved image
  of a stock root volume, into `~/fx4200/rootfs_b`.

## 1. The order

| Step | Result | Section |
|---|---|---|
| Vendor kernel, builds 1 to 5 | `Image` files, an output tree to build modules against | 2 |
| Outside modules | `michael_mic.ko`, `vxlan.ko` | 2.9 |
| Boot image | A signed Android boot image for `boot_b` | 3 |
| Open Wi-Fi driver | `compat.ko`, `cfg80211.ko`, `mac80211.ko`, `ath12k.ko` | 5 |
| Our C tools | `fx-loc`, `fx-radio`, `fx-sms`, `fx-band`, `fx-rmnet`, `fx-lcd`, `fx-speed` | 6 |
| Root file system | A UBIFS image for the `rootfs_b` volume | 4 |
| Checks | | 8 |
| Native kernel 6.18 | Builds. Never booted | 7 |

The Wi-Fi driver comes before the root file system because the image carries its modules.

## 2. The vendor kernel (Qualcomm msm-5.15 at 5.15.153)

### 2.1 Why this kernel

The stock firmware runs 5.15.153. The modem, the packet engine (IPA), rmnet and the LAN driver exist for this
unit only as stock kernel modules. A kernel of our own must load those modules. That means the same source,
the same configuration, the same compiler, the same version string, and the same symbol versions.

### 2.2 Source

- Qualcomm's public tree on CodeLinaro: `clo/la/kernel/msm-5.15`.
- The commit used: `d17db28a8`, on the first-parent line of branch `kernel.lnx.5.15.r62-rel`, dated
  2024-12-09, with `SUBLEVEL = 153`.
- How it was found (probe scripts, not in `build/`): the release branches were fetched shallow
  (`git fetch --shallow-since=2024-06-01 origin kernel.lnx.5.15.rNN-rel`) and walked for the commits where
  `SUBLEVEL` in the `Makefile` changes. A second probe then took the last first-parent commit of `r62` that
  does **not** contain the commit which adds the option `POWER_RESET_QCOM_REBOOT_REASON_BOOTPARAM`. Why that
  option is the marker: purpose not recorded. Our reading is that the stock configuration does not have it.
- **Failed:** branch `kernel.lnx.5.15.c28` has the chip's configuration fragment but did not build with the
  stock configuration.
- Qualcomm's own OpenWrt manifests for the SDX72 name `kernel.lnx.5.15.r68-rel`. It was not used.
- An earlier probe checked out another commit (`07a63f271`). What it was: purpose not recorded.
- Inseego's own drivers (screen, lights, sensors, USB-C logic) are not in the public tree.

### 2.3 Compiler

The stock kernel says it was built with Android clang 14.0.7, build `r450784e`, with thin LTO. The same
prebuilt was taken from AOSP's clang prebuilts (branch `master-kernel-build-2022`, folder `clang-r450784e`)
and put at `~/fx4200/clang`. Every build runs with:

```
export PATH=$HOME/fx4200/clang/bin:$PATH
make -C ~/fx4200/msm-5.15 O=<output tree> ARCH=arm64 LLVM=1 LLVM_IAS=1 CROSS_COMPILE=aarch64-linux-gnu- -j16
```

`LLVM=1 LLVM_IAS=1` selects clang, the LLVM linker and clang's own assembler. The same compiler was used so
that the build is as close to the stock one as it can be.

### 2.4 Configuration

The stock configuration comes from the unit. The stock kernel has `CONFIG_IKCONFIG_PROC`, so
`/proc/config.gz` on stock gives it. It was put in place by hand (from a probe script):

```
cp <stock kernel config> ~/fx4200/out/.config
make -C ~/fx4200/msm-5.15 O=~/fx4200/out ARCH=arm64 LLVM=1 LLVM_IAS=1 CROSS_COMPILE=aarch64-linux-gnu- olddefconfig
scripts/diffconfig <stock kernel config> ~/fx4200/out/.config
```

Measured: at the chosen commit the only options that drop out are Inseego's own (`MIFI_*`, `NVTL_*`,
`FB_NVTL_LCD`, `SX932X`, `AW35616_CC_LOGIC`).

### 2.5 Build 1 (`build/build.sh`)

The script changes the configuration, then builds `Image`:

```
scripts/config --file $O/.config -d MODULE_SIG_FORCE -d LOCALVERSION_AUTO \
    --set-str MODULE_SIG_KEY certs/signing_key.pem --set-str LOCALVERSION "-perf" \
    -d DEBUG_INFO_BTF --set-str SYSTEM_TRUSTED_KEYS ""
make ... olddefconfig
make ... LOCALVERSION=-HLA_2.27.1_OS_5.15.1.2_App_1.083.1.6_774-dirty \
    KBUILD_BUILD_USER=openwrt KBUILD_BUILD_HOST=fx4200 Image
```

| Parameter | Why |
|---|---|
| `-d MODULE_SIG_FORCE` | The stock modules are signed with the vendor's key. Our kernel does not have that key, so it must accept modules it cannot verify |
| `--set-str SYSTEM_TRUSTED_KEYS ""` | The stock configuration names a certificate file to build into the kernel (the notes call it a verity certificate). That file is the vendor's and we do not have it |
| `--set-str MODULE_SIG_KEY certs/signing_key.pem` | The stock value is a path in the vendor's build tree. This is the kernel's default, which makes the build create a key of its own. The scripts do not spell the reason out |
| `-d LOCALVERSION_AUTO` | No git suffix on the version string. The string must match the stock one exactly |
| `--set-str LOCALVERSION "-perf"` | The stock configuration already has `-perf`. Why it is set again: purpose not recorded |
| `-d DEBUG_INFO_BTF` | Purpose not recorded |
| `LOCALVERSION=-HLA_..._774-dirty` on the `make` line | See 2.6. This is what makes stock modules load |
| `KBUILD_BUILD_USER`, `KBUILD_BUILD_HOST` | Only the "built by" text in the kernel banner. Purpose not recorded. Put your own |

Measured: 6.5 minutes, `Image` about 37.5 MB.

### 2.6 The version string that makes stock modules load

A module only loads into a kernel whose release string equals the module's own ("vermagic"). The stock modules
say:

```
5.15.153-perf-HLA_2.27.1_OS_5.15.1.2_App_1.083.1.6_774-dirty SMP preempt mod_unload modversions aarch64
```

The release string is put together from three parts:

1. `5.15.153` from the source;
2. `-perf` from `CONFIG_LOCALVERSION`;
3. the `LOCALVERSION=` given on the `make` command line. Stock's third part is its firmware version with
   `-dirty` at the end.

So the build passes that third part by hand, and `LOCALVERSION_AUTO` is off so that nothing else is added.
**The string above belongs to one firmware version.** Read yours with `uname -r` on stock, or with `modinfo` on
any stock module, and use that.

Every later build, and every module built outside the kernel (sections 2.9 and 5), passes the same
`LOCALVERSION`.

### 2.7 The symbol-version check

The stock kernel uses `MODVERSIONS`: every exported symbol has a checksum, and a module records the checksum
of every symbol it uses. A module loads only if all of them match. A matching version string is not enough.

Measured after build 1: the 47 stock modules use 3604 kernel symbols, and **all 3604 checksums matched** our
build's `vmlinux.symvers`. That is the proof that the source, configuration and compiler are right.

The script that made this first comparison was not kept. The same method is in `build/bpchk16.sh`:
`modprobe --dump-modversions <module>` lists what a module recorded, and the kernel's side is
`vmlinux.symvers` in the output tree.

The later kernel scripts repeat the check in a cheaper form. Each one saves `vmlinux.symvers` before the
build and counts the lines that changed after it. A count of 0 means every module that loaded before still
loads.

### 2.8 Builds 2 to 5

All use the same `make` line and the same `LOCALVERSION`.

**Build 2 (`build/build2.sh`).** Adds `CONFIG_SPI_SPIDEV=y`, so that a program can drive the front screen's SPI
device from user space. Measured: 1 minute as an incremental build, 0 symbol versions changed.

**Build 3 (`build/k3.sh`).** The vendor kernel has the 5.15 wireless stack (cfg80211, mac80211) built in. A
newer stack cannot be loaded beside it. Build 3 turns them into modules that are simply never loaded:

```
scripts/config --file $O/.config -m CFG80211 -m MAC80211 -m VXLAN -m CRYPTO_MICHAEL_MIC
make ... Image modules_prepare
cp $O/vmlinux.symvers $O/Module.symvers
```

- **Module, not off.** Measured: switching the two options off changed 3005 symbol versions, which would have
  stopped the stock modem and IPA modules from loading. Setting them to `m` changed 0. Structure layouts that
  depend on these options stay as the stock modules expect.
- It uses a second output tree, `~/fx4200/out3`, copied from `~/fx4200/out` on the first run. Build 2 stays
  usable.
- `modules_prepare` and the copy to `Module.symvers` make the tree ready for outside module builds
  (2.9 and 5).
- Qualcomm's own Wi-Fi modules cannot load on build 3 or later. Build 2 is the way back to Qualcomm's Wi-Fi.

**Build 4 (`k4.sh`, not in `build/`). Do not use.** One source change in
`drivers/iommu/arm/arm-smmu/arm-smmu-qcom.c` (patch 0001 in `src/patches-vendor-kernel/`): Qualcomm's code
pins every "atomic" device group to strict IOMMU mode, and build 4 let all of them follow `iommu.strict`.
Together with `iommu.strict=0` on the kernel command line this took Wi-Fi from about 130 to about 480 Mbit/s.
**Failed:** it put the NAND controller in the batched mode too, and on 2026-12-25 the router died twice with
"Unhandled arm-smmu context fault from 1c98000.nand".

**Build 5 (`build/k5.sh`).** The same change for PCI devices only (patch 0002). The script restores the source
file from a pristine copy, edits it with `perl`, writes the diff to `$W/patches/`, and builds `Image`.

- It needs the pristine copy that `k4.sh` made. If you did not run build 4, make it first:
  `cp arm-smmu-qcom.c arm-smmu-qcom.c.fx-orig` in the driver's folder. Without it the script stops.
- Measured: 0 symbol versions changed against build 4. After boot, the NAND, USB and IPA groups were in
  strict mode and the Wi-Fi chip in the batched mode. Wi-Fi speed was unchanged from build 4. Three flash
  writes of 40 MB each ran clean.
- The change only has an effect with `iommu.strict=0` on the kernel command line (section 3).

**Build 6 is prepared, not built.** `k6prep.py` (not in `build/`) applied two small fixes to the vendor source
and wrote them as patches 0006 and 0007: a `gpiod_put` on a reset pin the board does not have (a WARN at
every boot), and a Qualcomm sysctl that is writable in every network namespace (a WARN each time a namespace
is made). No kernel has been built with them.

### 2.9 Modules built outside the kernel tree (`build/mmic.sh`, `build/vxlan.sh`)

Two modules are in the kernel source but not in the stock configuration.

- **Failed:** building one in-tree module by its own target (`make drivers/net/vxlan/vxlan.ko`). With LTO on,
  there is no rule for the `.lto.o` step.
- What works: copy the module's source files into an empty folder, write a two-line `Makefile`, and build it
  as an outside module against the prepared kernel tree:

```
printf 'obj-m += michael_mic.o\n' > $X/Makefile
make -C ~/fx4200/msm-5.15 O=~/fx4200/out3 ... LOCALVERSION=$LV M=$X modules
```

`michael_mic.ko` is needed by the open Wi-Fi driver (section 5). `vxlan.ko` is for VXLAN tunnels, which
are then plain OpenWrt settings (package `vxlan`, see `networks.md`); it stands in for OpenWrt's `kmod-vxlan`. `vxlan.sh` builds against `~/fx4200/out` (build 2); the module also loads on the later
builds, because no symbol version changed.

### 2.10 Scripts with kernel-like names that build nothing

`kmod2.sh` to `kmod7.sh` and `kmodlook.sh` are not part of the vendor kernel build. They are look-only probes
into the OpenWrt main tree, made while packaging kernel modules for the native target (section 7). They are
not in `build/`.

## 3. The boot image: pack and sign

The format and the signature are described in `boot-and-slots.md`. This section is how the files were made.

Two small Python programs do the work. Neither is specific to one kernel.

Two scripts whose names suggest packing do something else and are not in `build/`: `mlpack.sh` rebuilds only
the native device tree and lists the RAM disk inside the test kernel; `abpkg.sh` builds the slot tool as an
OpenWrt package.

### 3.1 `build/mkboot.py`: put our kernel into the stock image

```
python3 mkboot.py <stock-boot.img> <new-kernel-Image> <out.img> [--dtb file] [--cmdline-add 'words']
```

- It starts from **your saved stock boot image** and keeps its header: Android boot image, header version 2,
  page size 4096, no RAM disk.
- It swaps the kernel. Without `--dtb` it keeps the stock device tree blob (the two stock device trees). The
  vendor kernel images all reuse the stock device trees.
- It writes the new kernel and device tree sizes into the header and recomputes the header's id field (a SHA-1
  over each part followed by its length, as Android's own packer does).
- It refuses an image larger than 0x3300000 bytes less 4096. That is the room of the `boot` partition, and
  4096 is the two signature blocks that signing adds.
- Measured: packing the stock kernel back into the stock image gives the stock bytes.

### 3.2 `build/signboot.py`: sign

```
FX_BOOT_KEY=<key file> python3 signboot.py <in.img> <out.img> [extra command line words]
```

- It finds the end of the image from the header, and can append words to the kernel command line (the total
  must stay under 512 bytes).
- It signs twice. Each pass is SHA-256 over everything so far, then RSA with PKCS#1 v1.5 padding through
  `openssl pkeyutl -sign`, and the 256-byte signature is padded with zeros to 2048 bytes and appended. The
  second pass covers the image plus the first block.
- **The key.** The unit's boot loader checks boot images against a sample certificate that Qualcomm publishes
  with its Linux Embedded build recipes. The matching private key is the published sample verified-boot key
  from those same recipes. It is not in this repository, and the published copy of this script reads its
  path from `FX_BOOT_KEY`.
- Measured: signing the unmodified stock boot image this way reproduces the stock partition's bytes exactly.
  Do that test first on your unit. If the bytes differ, your boot loader trusts another key: stop.

### 3.3 The commands

The command lines for the vendor kernel images were typed by hand and not kept. This is their form, with
the file names the work folder holds for build 5 (`$W` is the work folder; these outputs are not in this
repository):

```
python3 mkboot.py <stock-boot.img> $W/build/Image-k5 $W/build/boot-k5.unsigned.img
python3 signboot.py $W/build/boot-k5.unsigned.img $W/build/boot-k5ow.img fxow=1 fxk=5 fxwifi=open iommu.strict=0
```

`FX_BOOT_KEY` must be set for the second line (3.2). The word list is the one the notes record for build 4,
with `fxk=5`.

The words added to the command line:

| Word | Why |
|---|---|
| `fxow=1` | Marks our system for the port's scripts |
| `fxk=N` | Which kernel build this is |
| `fxwifi=open` | From build 3 on: the open Wi-Fi stack is to be used |
| `iommu.strict=0` | From build 4 on: lets the SMMU change take effect (2.8) |

For the native first-boot image the commands are recorded:

```
python3 mkboot.py $W/build/boot-k5.unsigned.img $W/build/native/Image $W/build/native/boot-native.unsigned.img \
    --dtb $W/build/native/fx4200.dtb
python3 signboot.py $W/build/native/boot-native.unsigned.img $W/build/native/boot-native.img <words>
```

The words for that image and their reasons are in `../native/FIRST-BOOT.md`. Here the "stock image" argument
is one of our own unsigned images: only its header is reused.

### 3.4 A second packer, for the OpenWrt target

The draft OpenWrt target has its own packer, `native/openwrt/target/linux/qualcommmdm/image/mkabootimg.py`,
which builds the image from parts with no stock image as input. Measured (`abootcheck.py`, not in `build/`):
taking the build 5 image apart and packing the parts with that tool gives the same bytes. The OpenWrt target
leaves its images unsigned on purpose.

## 4. The root file system

### 4.1 The image builder (`build/ib.sh`, `build/ib24.sh`)

The userland is plain OpenWrt for generic 64-bit ARM, from the official image builder:

- `ib.sh` fetches `openwrt-imagebuilder-23.05.4-armsr-armv8.Linux-x86_64.tar.xz` from
  `downloads.openwrt.org/releases/23.05.4/targets/armsr/armv8`, checks it against the published `sha256sums`
  (and stops if it does not match), and unpacks it to `~/fx4200/ib/ib`.
- `ib24.sh [version]` does the same for 24.10 (default 24.10.8) into `~/fx4200/ib24/ib`. It reads the file
  name from `sha256sums` and unpacks either archive type (xz or zstd).

Why `armsr/armv8`: it is OpenWrt's generic 64-bit ARM target, and only its userland is taken. The image
builder's kernel is not used and its modules are thrown away (4.2, step 6).

### 4.2 `build/compose.sh`, step by step

Run as `bash compose.sh`. It uses `sudo` for everything in the root tree.

Three environment variables make a second build beside the main one: `FXIB` (which image builder), `FXXPKG`
(more packages), `FXTAG` (a suffix for the root folder and image name). They are not called `IB` or `TAG`
because those names clash with OpenWrt's own `make` variables.

1. **Overlay.** `$W/owrt/files` (this repository's `src/files`) is copied to `~/fx4200/files` and the scripts
   in it are made executable.
   The overlay's own `README.md` is left out of the copy. This repository's overlay lacks files the image
   needs (binaries, files from the stock firmware, an SSH key; `src/files/README.md`, "What was left out"),
   and the script stops here with their names instead of building an image without them. Put in first:
   - `usr/sbin/fx-band`, `fx-lcd`, `fx-loc`, `fx-radio`, `fx-rmnet`, `fx-sms`: built from `src/tools/` (section 6);
   - `usr/sbin/ubiattach`, `ubidetach` and `usr/bin/jool`, `jool_siit`: from OpenWrt's `mtd-utils` and Jool
     packages for this processor;
   - `etc/init.d/sysntpd`: OpenWrt 23.05.4's own file with `src/patches-openwrt/sysntpd-gps-candidate.patch`
     applied (`patch sysntpd < sysntpd-gps-candidate.patch`); `chkimg.sh` fails on an image without the hook;
   - `etc/dropbear/authorized_keys`: your SSH public key;
   - `lib/firmware/rtl_nic/rtl8168h-2.fw`: the 1G ports' firmware file, from linux-firmware;
   - `etc/fx/stock-passwd`, `etc/fx/stock-group`: from your unit's stock firmware (4.3).
2. **Wi-Fi key.** If `$W/keys/wifi-key.txt` exists, it is built in as `/etc/fx/wifi-key` (mode 600), so the
   network key stays the same across reflashes. Without the file the image makes a random key on first start.
3. **Image builder run.**

   ```
   make image PROFILE=generic FILES=$HOME/fx4200/files PACKAGES="luci ethtool ip-full ip-bridge vxlan iperf3 \
       coreutils-stty tcpdump strace ucode-mod-nl80211 ucode-mod-rtnl ucode-mod-uloop wireless-regdb iwinfo \
       bird2 bird2c chrony tc-tiny -procd-ujail $FXXPKG"
   ```

   | Package | Why |
   |---|---|
   | `-procd-ujail` (removed) | **Failed with it:** at the first boots the jailed services (dnsmasq, the time service) crash-looped. The note of the time blamed missing kernel namespaces. A later note says our configuration has namespaces. The cause is not settled; the package stays out |
   | `coreutils-stty` | BusyBox here has no `stty`. The scripts for the lights and the battery set up a serial port with it |
   | `ip-bridge` | The `bridge` command, for VLAN filtering on the LAN bridge |
   | `vxlan` | OpenWrt's own VXLAN settings (`proto 'vxlan'` in `/etc/config/network`), since 2026-12-27. It brings OpenWrt's `kmod-vxlan` along, whose module is for the image builder's kernel and goes in step 6 with the rest; step 7 puts in the one built for this kernel |
   | `ucode-mod-nl80211`, `-rtnl`, `-uloop` | Added when OpenWrt's own hostapd build came in. The notes do not say more |
   | `wireless-regdb`, `iwinfo` | Without the regulatory database every radio reports country "00"; `iwinfo` is what LuCI reads |
   | `chrony` | For GPS as a time source (step 5 switches its own start-up off) |
   | `tc-tiny` | For `etc/init.d/fx-queues`. Its kernel-module dependency goes away with the image builder's other modules in step 6; the schedulers are built into this kernel |
   | `bird2`, `bird2c` | OSPF in the gateway role (`fx-ospf` in the overlay) |
   | `iperf3`, `tcpdump`, `strace`, `ethtool`, `ip-full` | Test and debug tools |

4. **Unpack.** The root archive (`bin/targets/armsr/armv8/*rootfs.tar.gz`) is unpacked with `sudo tar` into
   `~/fx4200/owrt-root`. Every path that came from the overlay is then given to root.
   **Failed without this:** a key file owned by the build user once made the SSH service refuse the key.
5. **chrony stays passive.** Its start links and its interface hook are removed. The port's own time script
   starts it only when GPS is listed as a time source.
6. **Kernel modules.** `/lib/modules` from the image builder is deleted and replaced by the whole
   `/lib/modules` of the stock root file system. `/etc/modules.d/*` and `/etc/modules-boot.d/*` are emptied:
   OpenWrt's automatic module loading must not run, the port's scripts load what is needed in their own
   order.
7. **Our modules.** If present in `$W/build/`: `vxlan.ko` (with a line in `/etc/modules.d/50-vxlan`), and the
   open Wi-Fi set from `build/ath12k-6.16/s/` plus `michael_mic.ko`, in a folder `open16` under the kernel's
   module folder.
8. **Open Wi-Fi firmware.** `firmware-2.bin`, `amss.bin`, `amss_dualmac.bin` and the licence notice go to
   `/lib/firmware/ath12k/QCN9274/hw2.0/` (section 5.7).
9. **hostapd** (main build only, not with `FXTAG`). OpenWrt 24.10's `wpad` with its libraries goes to
   `/opt/owrt-wpad24`, and 23.05's to `/opt/owrt-wpad`, each a private folder. **Measured:** Qualcomm's hostapd made the access point send at
   20 MHz only on the open driver. 23.05's has no 802.11be; 24.10's has.
10. **The slot tool.** Stock `/sbin/abctl` goes to `/opt/fx/bin`, with the stock libraries it needs in
    `/opt/fx/lib`.
11. **Stock bundles.** Five archives made from the stock firmware are unpacked over the root (4.3).
    `tar --no-same-owner` is required. **Failed without it:** the archives' top entry made `/` belong to the
    build user.
12. **24.10 only:** `hostapd` and `wpa_supplicant` in `/usr/sbin` become links to OpenWrt's `wpad`; Qualcomm's
    two programs are renamed with `.qca`.
13. **Three `wifi` commands.** Stock's `/sbin/wifi` is kept as `/sbin/wifi.qca`, OpenWrt's as
    `/sbin/wifi.owrt`, and the overlay's `sbin/wifi.fx` becomes `/sbin/wifi`.
14. **Two files for the stock programs.** Stock's `/etc/gpfspath_le_oem_config.xml` is copied in (the modem's
    file service reads it). `/etc/ld-musl-aarch64.path` is written with
    `/lib:/usr/lib:/usr/local/lib:/opt/nvtl/lib`, which adds two stock library folders to the C library's
    search path. Purpose not recorded in the script.
15. **`qmicli` in a private folder.** OpenWrt's `qmi-utils` and its libraries are unpacked into `/opt/qmi`.
    They must not go into `/usr/lib`: OpenWrt's glib would replace the stock glib that Qualcomm's programs
    use.
    The same for OpenWrt's `openssl` command (`openssl-util`, `libopenssl3`, `libopenssl-conf`), unpacked
    into `/opt/ossl` and called through `fx-openssl`: the `libcrypto.so.3` in `/usr/lib` is the stock
    firmware's, which the Wi-Fi control programs and Qualcomm's programs were built for. Do not
    `opkg install openssl-util` on a running unit for the same reason. `chkimg.sh` checks that the two
    differ.
16. **Start order links** in `/etc/rc.d`: `S00fx-deadman`, `S05fx-hw`, `S11fx-ledd`, `S12fx-lcdd`,
    `S96fx-radio`, `K10fx-radio`.
17. **Owners and modes.** Everything under `/opt`, `/system`, `/usr/sbin`, `/sbin`, `/etc/fx` and the module
    tree goes to root. The SSH folder is 700 and its key list 600.
18. **The UBIFS image** (4.4).

### 4.3 What comes from your unit's stock firmware

None of this is in the repository. All paths are in the stock root file system unless noted.

| Goes into the image as | Taken from stock | Made by |
|---|---|---|
| `/lib/modules/` | The whole `/lib/modules/` tree (47 modules on this firmware: IPA, rmnet, the LAN driver and more) | `compose.sh` directly |
| `/opt/fx/bin/abctl`, `/opt/fx/lib/*` | `/sbin/abctl`; from `/lib` and `/usr/lib`: `libabctl.so.0`, `libgpt.so.0`, `libgthread-2.0.so.0`, `libglib-2.0.so.0`, `libstdc++.so.6`, `libgcc_s.so.1`, `libpcre2-8.so.0`, `libintl.so.8`, `libiconv.so.2`, `libffi.so.8` | `compose.sh` directly |
| `wifi-ov.tgz`: Qualcomm's Wi-Fi stack | Every file of these stock packages, by their package file lists in `/usr/lib/opkg/info/`: `kmod-qca-cnss`, `kmod-qca-wifi-cpe-profile`, `qca-cnss-daemon`, `qca-cfg80211`, `qca-cfg80211tool`, `qca-wifi-scripts`, `qca-hostap`, `qca-hostapd-cli`, `qca-wpa-supplicant`, `qca-wpa-cli`, `wlan-iw`, `athdiag`, `qca-acfg`, `libwpa2`, `wpa-supplicant-8-lib`, `wireless-tools`, `libroxml2`, `libqrtr-glib`; the `/lib/firmware` entries of package `wifi`; every library those programs need and OpenWrt lacks | `wifipack.sh` |
| `modem-ov.tgz`: modem helpers | `/usr/sbin/tftp_server`, `/usr/sbin/rmt_storage`, `/usr/bin/diag-router`, `/usr/bin/qseecomd`, `/usr/bin/ssgtzd`, `/usr/bin/time_daemon`, `/usr/bin/qwesd`, `/sbin/leprop-service`, `/etc/initscripts/start_smem-mailbox_le`, `/etc/initscripts/sfs_config`, `/etc/initscripts/diag-script`, `/etc/scripts/partition-symlinks.sh`, `/etc/scripts/user_permissions.sh`, `/etc/init.d/qwes_license_store`, `/etc/init.d/create_qwes_ipc`, `/lib/modules/smcinvoke.ko`, and the libraries they need | `modempack.sh` |
| `ipacm-ov.tgz`: the packet engine's configuration service | `/usr/bin/ipacm`, `/etc/data/ipa`, `/etc/data/ipa_config.txt`, `/sysconf/config/ipa_interfaces`, `/etc/config/ipa_interfaces`, `/etc/init.d/ipacm.init`, and the libraries it needs | `ipacm.sh` |
| `slib-ov.tgz`: `/opt/fx/slib/` | `/lib/libc.so` and `/lib/libgcc_s.so.1` | `slib.sh` |
| `system-rfs.tgz` | The `/system/rfs` link tree that the modem's file server needs | Not scripted |
| `/sbin/wifi.qca` | `/sbin/wifi` | Not scripted |
| `/etc/gpfspath_le_oem_config.xml` | The same path | `compose.sh` directly |

Notes on the bundle scripts (not in `build/`, see `build/README.md`):

- They find the libraries a program needs by reading its `NEEDED` entries with `readelf`, over and over
  until nothing is missing. A library that OpenWrt's root already has is not copied. `closure.py` is that
  search as a helper.
- **Why the stock C library is bundled (`slib.sh`).** Measured: stock's `libc.so` and `libgcc_s.so.1` differ
  from OpenWrt 23.05.4's, and stock programs run on OpenWrt's copies crashed (the packet engine's service,
  the secure-world helper, a UBI tool at exit). The overlay's `fx-stock` runs a stock program through the
  stock loader with `/opt/fx/slib` first.
- Lists of the stock firmware's service users (`etc/fx/stock-passwd`, `stock-group`) are also needed by the
  overlay. Make them from your unit.

Also added, not from stock and not from this repository:

- `ipk.tgz`: OpenWrt 23.05.4 packages for `/opt/qmi`, fetched by `getipk.py` (not in `build/`) from
  `downloads.openwrt.org/releases/23.05.4/packages/aarch64_generic/` with their dependencies.
- `ossl-ipk.tar`: the three OpenWrt 23.05.4 packages for `/opt/ossl` (3.0.18-1), fetched with
  `opkg download` on the unit from the same feed and packed by hand.
- OpenWrt 24.10.8's `wpad-mbedtls` and its libraries, fetched by `wpad24.py` and packed by `wpad24pack.sh`
  (not in `build/`) from the 24.10.8 package feed of the same architecture.
- OpenWrt 23.05.4's `wpad` binary. How it was fetched: not scripted.

### 4.4 The UBIFS image

```
sudo mkfs.ubifs -m 4096 -e 253952 -c 1446 -x lzo -F -r $R -o owrt-rootfs.ubifs
```

| Parameter | Why |
|---|---|
| `-m 4096` | Minimum I/O unit: the NAND page size |
| `-e 253952` | Logical erase block size. The flash has 256 KB blocks (262144 bytes); UBI keeps two pages of each block for its own headers; 262144 less 2 x 4096 is 253952 |
| `-c 1446` | The most erase blocks the file system may ever use. Purpose of this exact number not recorded. It has to fit the `rootfs_b` volume, which keeps the size it was made with (the UBI device has no free blocks). Check your volume with `ubinfo` |
| `-x lzo` | LZO compression. Why LZO: purpose not recorded |
| `-F` | Sets the "fix up free space on first mount" flag. Purpose not recorded |
| `-r $R` | The composed root tree. Run as root so owners and device nodes are kept |

The result is a volume image, not a UBI image: it is written into the existing volume with `ubiupdatevol`.
Measured sizes: 51.5 MB for the first complete image, about 72.6 MB for the seventh.

### 4.5 The 24.10 userland (`build/compose24.sh`). Built, never booted

`compose24.sh` sets `FXIB` to the 24.10 image builder, `FXTAG=24`, and adds the ucode modules the owner's
Wi-Fi manager agent needs plus `wpad-mbedtls`, `wifi-scripts`, `usteer` and `iw`. It then runs `compose.sh`.
The result is `owrt24-rootfs.ubifs` and the root tree `~/fx4200/owrt-root24`.

Checked on the PC only (`peek24.sh`, not in `build/`, a chroot under `qemu-user`): all 12 ucode modules load,
OpenWrt's own `wpad` sits at `/usr/sbin/hostapd`, and every script of the overlay parses with that system's
shell. It has not been written to a unit.

### 4.6 A newer ucode beside the system's (`build/ucode24.py`). Tried off the unit only

A program written for a newer OpenWrt's ucode does not run on 23.05: its ucode has no `uclient`, `digest`,
`log`, `socket` or `struct` module, and they are not packaged for it. The owner's Wi-Fi manager agent is
such a program. Rather than move the whole userland for it (4.5), the newer interpreter can sit in a folder
of its own, the way the newer hostapd does:

```
python3 build/ucode24.py aarch64_generic out/owrt-ucode24      # x86_64 for a virtual router
cp build/ucode24.wrapper out/owrt-ucode24/ucode && chmod 755 out/owrt-ucode24/ucode
```

`ucode24.py` fetches OpenWrt 24.10.8's `ucode`, twelve modules (fs, uci, ubus, uloop, uclient, math, log,
digest, socket, rtnl, nl80211, struct) and every library they link against: 23 packages, 2.7 MB unpacked for
64-bit ARM. The folder is meant for `/opt/owrt-ucode24`.

`ucode24.wrapper` (installed as the folder's `ucode`) starts the real program through the C library's
loader with `--library-path`, so the folder's libraries are used by it alone. `LD_LIBRARY_PATH` is never
set: the programs it starts (`uci`, `ubus`, `iw`) run on the system's libraries as always. A service that
needs it puts the folder first in its `PATH`, or its scripts name the wrapper on their first line.

Tried on 2026-12-26 in the LuCI lab's virtual router (a real 23.05.4, the same C library version as the
unit): everything loaded comes from the folder; `ubus` both ways against 23.05's `ubusd` (calls out, an
object published and called by the system's own `ubus` program, an event heard); `uci` read and written,
read back by the system's `uci`; the log; an HTTPS request that trusts one given certificate file, and
refuses a stranger's certificate and a wrong host name. The 64-bit ARM build loads all twelve modules under
`qemu-user` inside the 23.05.4 root tree. **Not on a unit yet.** Open there: the `nl80211` module against
the backported 6.16 `cfg80211` with two radios on one phy.

## 5. The open Wi-Fi driver: backports 6.16 ath12k on the 5.15 kernel

This is the part with the most hand work. The result is four modules built against kernel build 3's tree:
`compat.ko`, `cfg80211.ko`, `mac80211.ko`, `ath12k.ko`.

### 5.1 Which backports release, and what failed

"Backports" is the Linux wireless stack of a newer kernel, packaged to build as modules for an older one.
The tarballs are the ones OpenWrt uses, from `sources.openwrt.org` (`build/bpget.sh`).

| Release | Result |
|---|---|
| 6.6.15 | **Builds** with a small fix script (`bpfix.sh`, `bpfix2.sh`, not in `build/`). **Fails at run time:** the Wi-Fi firmware crashes the moment the WMI init command is sent. Measured with three firmware versions, the same each time. So it is that driver's start-up for a chip with two radios, not the firmware's age. Dead end |
| 6.9.9, 6.12.61 | The notes say only "too new for 5.15". Whether a full build was tried is not recorded. Not pursued |
| 6.16 | **Works** (2026-12-24), with the changes below. Chosen because mainline 6.16 is the first to pick the two-radio firmware image by itself from the board id |

OpenWrt builds these tarballs on kernel 6.6 and later only. The compatibility headers for anything older were
dropped from them. Most of the work below is putting back what a 5.15 kernel lacks.

### 5.2 The steps

```
bash bpget.sh 6.16        # fetch and unpack into ~/fx4200/bp/backports-6.16
bash bpfix16.sh           # every change of 5.3 to 5.5 (can be run again: it restores each file first)
bash bp.sh 6.16           # configure and build; copies the modules to $W/build/ath12k-6.16/
bash bpchk16.sh           # check the modules against the kernel
bash strip16.sh           # debug information out, into $W/build/ath12k-6.16/s/
```

`bp.sh` **must be given the version.** Its default is 6.12.61, a leftover from the first trials.

`bp.sh` writes this configuration as `defconfigs/fx4200` in the backports tree and builds with it:

```
CPTCFG_CFG80211=m
CPTCFG_CFG80211_DEFAULT_PS=y
CPTCFG_CFG80211_DEBUGFS=y
CPTCFG_CFG80211_CERTIFICATION_ONUS=y
# CPTCFG_CFG80211_REQUIRE_SIGNED_REGDB is not set
CPTCFG_MAC80211=m
CPTCFG_MAC80211_DEBUGFS=y
CPTCFG_WLAN=y
CPTCFG_WLAN_VENDOR_ATH=y
CPTCFG_ATH12K=m
CPTCFG_ATH12K_DEBUG=y
CPTCFG_ATH12K_DEBUGFS=y
```

```
make -C $B KLIB=$O KLIB_BUILD=$O ARCH=arm64 LLVM=1 LLVM_IAS=1 CROSS_COMPILE=aarch64-linux-gnu- \
    LOCALVERSION=$LV -j16 defconfig-fx4200
make -C $B ... (the same)
```

| Parameter | Why |
|---|---|
| `KLIB=$O KLIB_BUILD=$O` | The kernel to build against: build 3's output tree (`~/fx4200/out3`), prepared with `modules_prepare` and holding `Module.symvers` |
| `LLVM=1 LLVM_IAS=1`, the vendor clang on `PATH` | Modules must come from the same compiler as the kernel |
| `LOCALVERSION=$LV` | The same string as the kernel build, so the modules' version string matches (2.6) |
| `CERTIFICATION_ONUS=y`, `REQUIRE_SIGNED_REGDB` off | Purpose not recorded. In the kernel's own option file the second can only be switched off when the first is on |
| `CFG80211_DEFAULT_PS=y`, the `DEBUG` and `DEBUGFS` options | Purpose not recorded |

A warning that belongs here: on this build, reading files under `/sys/kernel/debug/ieee80211/` on the unit
crashed it (see `wifi.md`).

### 5.3 Part one of `bpfix16.sh`: use the kernel's own MHI, QRTR and QMI helpers

The backports tarball carries its own copies of three kernel pieces that ath12k uses: the MHI bus, the QRTR
socket family, and Qualcomm's QMI helper library. On this unit the modem needs all three **built into the
kernel**. A second copy loaded as modules would define the same symbols twice. So the copies are taken out
of the backports build and the kernel's are used:

| # | File | Change |
|---|---|---|
| 1 | `drivers/net/wireless/ath/ath12k/Kconfig` | The lines `select QCOM_QMI_HELPERS`, `select MHI_BUS`, `select QRTR`, `select QRTR_MHI` are deleted. So is `select PCI_PWRCTRL_PWRSEQ`: the script gives no reason for that one; 5.15 has no such facility |
| 2 | `Makefile.kernel` | The lines that build `drivers/bus/mhi`, `net/qrtr` and `drivers/soc/qcom` are deleted |
| 3 | `local-symbols` | `QRTR*`, `MHI_BUS*` and `QCOM_QMI_HELPERS=` are deleted, so these names mean the kernel's options again |
| 4 | `Kconfig.sources` | The entries for `bus/mhi`, `net/qrtr` and `soc/qcom` are deleted |
| 5 | Six headers: `include/linux/mhi.h`, `include/linux/mhi_ep.h`, `include/linux/soc/qcom/qmi.h`, `include/linux/qrtr.h`, `include/uapi/linux/qrtr.h`, `include/trace/events/qrtr.h` | Renamed with `.unused`, so the kernel's own headers are found instead |

### 5.4 Part two: what a 5.15 kernel lacks

New compatibility headers, written into `backport-include/`. Each one passes through to the kernel's own
header where the kernel is new enough.

| # | File | What it adds | Why |
|---|---|---|---|
| 6 | `linux/args.h` (new file) | Includes `linux/kernel.h` | The header is new in 6.6. `COUNT_ARGS` and `CONCATENATE` lived in `linux/kernel.h` before |
| 7 | `Makefile.kernel` | `-Wno-declaration-after-statement` beside `-std=gnu11` | Newer kernels allow a declaration after a statement. 5.15 still warns, and the warning is an error here |
| 8 | `linux/cleanup.h` (new file) | `guard()`, `scoped_guard()`, `__free()`, `no_free_ptr()`, `DEFINE_CLASS`, `DEFINE_GUARD`, `DEFINE_FREE` | New in 6.5. It is the 6.5 text, with `__maybe_unused` on the guard variable: clang 14 counts a variable that exists only for its cleanup as unused |
| 9 | `linux/mutex.h` (new file) | `DEFINE_GUARD(mutex, ...)` | So `guard(mutex)(...)` works, as the newer `mutex.h` declares it |
| 10 | `linux/slab.h` (appended) | `DEFINE_FREE(kfree, ...)` | So `__free(kfree)` works |
| 11 | `linux/jiffies.h` (new file) | `secs_to_jiffies()` | New in 6.13 |
| 12 | `kunit/static_stub.h` (new file) | `KUNIT_STATIC_STUB_REDIRECT` as a no-op | New in 6.3 |
| 13 | `linux/timer.h` (appended) | `timer_delete()` as `del_timer()` | The new name does not exist before 6.2 |
| 14 | `linux/interrupt.h` (appended) | `irq_set_affinity_and_hint()` as `irq_set_affinity_hint()` | New in 5.17. In 5.15 the older call also applies the mask, which is what the new one does |
| 15 | `linux/mhi.h` (new file) | `mhi_power_down_keep_dev()` as `mhi_power_down()` | New in 6.10. Before it there was only one way to power down. This header wraps the kernel's MHI header, which change 5 made visible |

Source lines written for newer kernels:

| # | File | Change | Why |
|---|---|---|---|
| 16 | `net/wireless/sysfs.c` | `wiphy_namespace()` takes a plain `struct device *` | The callback's argument is not `const` yet in 5.15 |
| 17 | `net/wireless/nl80211.c` | `nl80211_pre_doit()` and `nl80211_post_doit()` take `struct genl_ops`; the `.resv_start_op` line is deleted | 5.15's generic netlink has no split operations and no such field |
| 18 | `net/wireless/core.c` | `netns_immutable` becomes the `NETIF_F_NETNS_LOCAL` feature flag, in three places | The field does not exist yet; the flag is how older kernels say the same |
| 19 | Five trace headers: `net/wireless/trace.h`, `net/mac80211/trace.h`, `net/mac80211/trace_msg.h`, `drivers/net/wireless/ath/trace.h`, `drivers/net/wireless/ath/ath12k/trace.h` | Every `__assign_str(x)` gets its source back as a second argument, read from the matching `__string(x, src)` | The one-argument form is 6.10 |
| 20 | `net/mac80211/iface.c` | The per-CPU traffic counters are allocated at interface creation, freed on the error path, and freed by a destructor | Before 6.7 the driver owns these counters; the core does not allocate them |
| 21 | `net/mac80211/iface.c` | `.ndo_get_stats64 = dev_get_tstats64` in the three sets of device operations | Before 6.7 nothing reads those counters unless the device says so. Without it the interface counters stay at 0 |
| 22 | `net/mac80211/ethtool.c` | The two extra arguments of the ring parameter calls only from 5.17 on | The calls had two arguments before |
| 23 | `ath12k/qmi.c` | The QMI message tables lose `const` | 5.15's QMI helpers take them without it |
| 24 | `ath12k/pci.c` | `msi_desc->msi_attrib.is_64` | The descriptor's layout before 5.17 |
| 25 | `ath12k/pci.c`, `ath12k/ahb.c`, `ath12k/ce.h` | The copy engine's interrupt work goes back from a work item on `system_bh_wq` to a tasklet | That work queue is 6.9. The driver itself used a tasklet until 6.15: same context, same handler body |
| 26 | `ath12k/mhi.c` | Before 6.8, the firmware image is given to MHI as a file name (`amss.bin`, or `amss_dualmac.bin` for a two-radio board) instead of as data in memory | 5.15's MHI can only load an image by file name. This is why the images must be unpacked from `firmware-2.bin` (5.7) |
| 27 | `net/mac80211/scan.c` | `max()` becomes `max_t(unsigned long, ...)` | 5.15's `min`/`max` refuse an unsigned value against a signed constant. Same result |
| 28 | `ath12k/debugfs_htt_stats.c` | `min()` becomes `min_t(u32, ...)` | The same |

### 5.5 Part three: changes that are not compile fixes

| # | File | Change | Why |
|---|---|---|---|
| 29 | `ath12k/debug.c` | The driver's debug messages are printed at "info" level | This kernel has no dynamic debug. `dev_dbg` is compiled out and `KERN_DEBUG` is hidden, so `debug_mask=` showed nothing |
| 30 | `ath12k/wmi.c` | A direct-buffer user the driver does not know (the firmware names module ids 2 and 3) is skipped | **Failed without it:** the driver gave up on the firmware's whole "service ready" message |
| 31 | `ath12k/mhi.c` | A module parameter `board_id` | The driver picks the two-radio firmware image when the chip's board id has bit 0x1000. This unit's chip has no board id programmed. `insmod ath12k.ko board_id=0x1003` stands in for it |

### 5.6 Checking and proving the build

- `build/bpchk16.sh` checks each of the four modules: every undefined symbol must come from the kernel or from
  one of the other three; every symbol checksum the module recorded must equal the kernel's; the version
  string must be the kernel's. It prints "result: OK" or "PROBLEMS".
- `build/bprepro16.sh` proves that nothing depends on leftovers: it sets the worked-on tree aside, unpacks
  the tarball again, runs `bpfix16.sh`, `bp.sh 6.16` and `bpchk16.sh`, and compares the modules with the
  copies in `$W/build/`. Its result on the day was not written down.
- While the shims were being found, three helper scripts drove the loop (not in `build/`): `bpk16.sh` builds
  with `make -k` so that one run shows every error; `bperr.sh` lists the distinct errors with counts;
  `bpi16.sh` reruns the fix script but keeps the time stamps of files it did not change, so `make` rebuilds
  only what changed. `bpk16x.sh` tries extra configuration options.
- `bp1.sh` to `bp7.sh` (not in `build/`) are **not** part of this build. They are look-only probes into OpenWrt main's
  `mac80211` package, made for the native target's QMI helper question (section 7.4).

### 5.7 What else the driver needs at run time

- **`michael_mic.ko`** (`build/mmic.sh`, section 2.9). **Failed without it:** every station failed to join
  with "failed to setup rx defrag context".
- **Firmware.** The open firmware for QCN9274 hw2.0 from linux-firmware (`ath12k/QCN9274/hw2.0/`:
  `firmware-2.bin` and its notice file). Because of change 26 the two images inside it must also sit beside
  it as files:

  ```
  python3 fw2split.py firmware-2.bin split/      # writes amss.bin, m3.bin, amss_dualmac.bin
  ```

  `compose.sh` expects `firmware-2.bin`, `Notice.txt`, `split/amss.bin` and `split/amss_dualmac.bin` under
  `$W/build/fw-ath12k/`.
- **The board file** of your own unit. `fx-wifi-open` copies it at first use from the stock firmware folder
  `/lib/firmware/qcn9224/`. That folder should arrive with the Wi-Fi bundle of 4.3; this was not checked for
  this page.
- **A kernel from build 3 on**, started with `fxwifi=open`.

### 5.8 Three driver fixes made after the first working build

Each was made by a script that edits one file, rebuilds, and writes a diff. The diffs are in
`src/patches-vendor-kernel/`; the scripts are not in `build/`.

| Patch | Script | File | What |
|---|---|---|---|
| 0003 | `scanfix.sh` | `ath12k/mac.c` | A scan of all channels gave one radio the other radio's channels. **Failed before:** the firmware stopped answering and the whole chip restarted |
| 0004 | `apscan.sh` | `net/mac80211/cfg.c` | An access point interface may scan without a special flag, as OpenWrt's own mac80211 patch does. **Failed before:** LuCI's scan returned nothing |
| 0005 | `tdfix.sh` | `ath12k/pci.c` | The chip is reset before a register is cleared at power down. **Failed before:** an IOMMU write fault at every driver unload and shutdown. Measured after: 6 unload and load cycles with no fault |

To rebuild the driver that runs today: run `bpfix16.sh`, apply the three diffs in the backports tree
(`patch -p1`), then `bp.sh 6.16`.

**Order matters.** `bpfix16.sh` restores every file it touches from a `.orig` copy each time it runs, and
`pci.c` is one of them. Running it again removes patch 0005. Apply the diffs after it, every time.

How the fixed modules got from each script's own output folder into `build/ath12k-6.16/s/`: by hand.

One more script, `caldb.sh` (not in `build/`), was an experiment: it hands the firmware a calibration file saved by the stock
system. Measured: the firmware accepted it and neither rates nor speed changed. It is not part of the build.

## 6. Our own C tools

Sources are in `src/tools/`. All are built static for 64-bit ARM with the distribution's cross compiler, so
one binary runs on OpenWrt's C library and on the stock one:

```
aarch64-linux-gnu-gcc -O2 -static -s -Wall -o build/fx-loc   fxloc.c   -lm
aarch64-linux-gnu-gcc -O2 -static -s -Wall -o build/fx-radio fxradio.c -lm
```

- `bsig.sh` (not in `build/`, it is these two lines in a loop) builds `fx-loc` and `fx-radio`.
- `mkrmnet.sh` (not in `build/`) builds nothing. Despite its name it only looks at an existing `fx-rmnet` binary and at which
  compilers are installed. The command that built `fx-rmnet`, `fx-lcd` and `fx-speed` was typed by hand; the
  notes say only "static, `aarch64-linux-gnu-gcc`". `fx-sms` was built the same way. `src/tools/README.md`
  gives the same command form for all six.
- `fx-band` is built by `src/tools/bandlab/build.sh`, which runs its tests first.
- The six image tools (`fx-loc`, `fx-radio`, `fx-sms`, `fx-band`, `fx-rmnet`, `fx-lcd`) are placed in the overlay's
  `usr/sbin` by hand before `compose.sh` runs; `fx-speed` is a bench tool and stays out of the image. `chkimg.sh` (8.2)
  then confirms that the image holds the same bytes.

## 7. The native kernel (Linux 6.18). Builds, never booted

The goal and the rules are in `upstream-plan.md`. This section is only how the trees were built. The vendor
clang 14 is too old for mainline, so these builds use the distribution's `gcc` cross compiler:

```
make -C <source> O=<output> ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j16 <targets>
```

### 7.1 Sources (`build/mlget.sh`)

`mlget.sh` reads `https://www.kernel.org/releases.json`, fetches the newest stable release into
`~/fx4200/ml/linux` (7.4 on the day), and lists what that tree already has for this chip family. It leaves
`releases.json` in `~/fx4200/ml/`. **`ml618.sh` reads that file**, so run `mlget.sh` first.

`mlbuild.sh` (not in `build/`) was the first step on that newest tree: `defconfig`, the board file copied
in, one line added to the device tree `Makefile`, then `Image.gz` and the device trees. Measured: it builds.
The work then moved to 6.18, the kernel OpenWrt's main branch uses, and `mlbuild.sh` was not used again.

### 7.2 The patched 6.18 tree (`build/ml618.sh`)

1. Takes the first 6.18 release in the list (6.18.71 on the day) from `cdn.kernel.org` and unpacks it.
2. Applies every `native/patches/*.diff` with `patch -p1`. A patch that is already in (a reverse dry run
   succeeds) is skipped, so the script can be run again.
   The three upstream backports (`../native/README.md`, "Upstream backports") are not among them: they are
   other people's changes and are not in this repository. Apply them to the tree by hand after this step.
   Without them the tree has no driver for the unit's watchdog, and 7.3 stops.
3. Copies `native/sdx75-inseego-fx4200.dts` in and adds its line to
   `arch/arm64/boot/dts/qcom/Makefile` after the reference board's.
4. `defconfig`, then the board's device tree, then `Image.gz`. Output tree `~/fx4200/ml/out618`.
5. Runs the kernel's style check on every patch and on the board file:

   ```
   ./scripts/checkpatch.pl --no-tree --ignore FILE_PATH_CHANGES,COMMIT_MESSAGE,MISSING_SIGN_OFF,EMAIL_SUBJECT <patch>
   ./scripts/checkpatch.pl --no-tree -f arch/arm64/boot/dts/qcom/sdx75-inseego-fx4200.dts
   ```

   The four ignored classes are about mail format and the sign-off tag. The diffs here are plain diffs with
   no tag on purpose (see `../native/UPSTREAM.md`).

`mldtb.sh` (not in `build/`) rebuilds only the board's device tree in that tree and counts three nodes in
the result as a quick test. `mlobj.sh` compiles single objects.

### 7.3 The first-boot test kernel (`build/mlfirst.sh`)

A kernel made to answer one question: does it start, and what does it see. It has its own output tree,
`~/fx4200/ml/out618fx`, on the source tree that `ml618.sh` patched.

- **RAM disk inside the kernel.** A file list in the kernel's own `gen_init_cpio` format is written and given
  as `CONFIG_INITRAMFS_SOURCE`. It holds BusyBox and the C library from the 24.10 root of section 4.5, a
  few device nodes, and `native/boot/init` as `/init`. So `compose24.sh` must have run first.
- **Slim configuration.** The script's own comment gives the reason: the boot partition takes about 53 MB
  and "the stock configuration's image is 50 MB". Starting from `defconfig` the script switches off every other chip family, then graphics,
  sound, media, Bluetooth, most file systems, virtualization, SCSI and ATA, other vendors' network drivers,
  debug information, and loadable modules (`MODULES` off: everything is built in).
- **Switched on:** `PSTORE`, `PSTORE_RAM`, `PSTORE_CONSOLE`, `PSTORE_PMSG` (the report is read from the crash-log memory
  after the test), the PCIe and USB PHY drivers, the USB network gadget, `GUNYAH_WATCHDOG`, `R8169`,
  `MTD_UBI`, `UBIFS_FS`, `PCIE_QCOM`, `DEVTMPFS`, `BLK_DEV_INITRD`, `WATCHDOG`.
  `GUNYAH_WATCHDOG` exists only with the backports in the tree. The script checks the settled configuration
  for it and stops if it is missing, since the kernel's `olddefconfig` drops an unknown option silently.
- **The board file in its first-boot form.** The script builds `native/sdx75-inseego-fx4200-firstboot.dts`: the
  board file with the two 2.5G MACs, their PHYs and PCS, the IPA data path and the modem processor switched
  off. Their drivers are in this kernel all the same (the settled configuration has `STMMAC_ETH`, `QCOM_IPA`
  and `QCOM_Q6V5_PAS` built in), so the switched-off nodes are what keeps them from starting. Run from this
  repository's files on 2026-12-26 in a scratch folder: the script ends with a kernel image of about 38.7 MB and the
  first-boot device tree.
- `--set-str CMDLINE "" -d CMDLINE_FORCE`: no built-in command line, and none forced over the boot loader's.
  Purpose not recorded in the script.
- Result: `Image`, `fx4200.dtb` and the configuration in `$W/build/native/`. Packed and signed as in 3.3,
  the image is 38.7 MB.

`mlre.sh` (not in `build/`) is the quick rebuild after a change to the RAM disk or the board file. It also
switches `GUNYAH_WATCHDOG` on and `QCOM_WDT` off: the unit runs under a hypervisor and only the hypervisor's
watchdog is usable.

**None of this has been started on a unit.**

### 7.4 The other native scripts

Not in `build/`. Named here so the documents in `native/` can be followed.

- `dtcheck.sh` regenerates the patches and runs the kernel's own checks: `dt_binding_check` on the binding
  files we touch, `dtbs_check` (`CHECK_DTBS=y`) on the board's device tree, and `checkpatch.pl` on every
  patch. Recorded result: all clean. It calls the generator scripts, which are not published; the patches in
  `native/patches/` are their output.
- `owtarget.sh install | tools | kconfig | kernel | image` (this one is in `build/`) copies the draft target
  from `native/openwrt/` into an OpenWrt main work tree and builds it. It sets a plain `PATH` first: OpenWrt refuses a `PATH` with
  spaces, which a Windows host adds. `native/openwrt/README.md` has the steps and the measured result.
- `applynew.sh` is a dry run of each native patch against the newest mainline tree.

## 8. The checks

### 8.1 `build/lint.sh`

shellcheck over every `#!/bin/sh` script of the overlay:

```
shellcheck -s dash -S warning -e <list> -f gcc <files>
```

`-s dash` because dash is the nearest dialect shellcheck knows to BusyBox's shell. `-S warning` shows
warnings and errors only. The `-e` list switches off 24 checks; most do not fit BusyBox's shell, and two
are idioms the scripts mean (`a= b= c=` to empty several names, and a `case` pattern held in a name).

Recorded result (2026-12-26, 60 scripts): nine notes, each read, none a fault:

| Where | What shellcheck says | Why it stays |
|---|---|---|
| `fx-control` line 64 | a loop over one quoted name runs once | meant: the loop is there for the test on its one file |
| `fx-control` line 94, `fx-up` line 18 | the word `done` wants a semicolon before it | the word is data (`[ "$a" = done ]`, `echo fx-up done`) |
| `fx-hostapd` line 11 | `exec` inside a loop ends the script | meant: the first hostapd found is the one to run |
| `fx-wifi-open` line 88 | `else if` could be `elif` | style |
| `fx-wifi-open` line 331 | a loop over `ls` output | the names are the kernel's interface names, which have no spaces |
| `fx-trial` lines 232 to 248 | it cannot follow the quoting (three notes) | BusyBox's shell and dash both read the file (`sh -n`). An earlier version of the recorder ran on the unit; this one has not |

`sh -n` on the router's own shell is the check that counts for syntax; this one finds habits. It did not find
the one real fault of this kind so far: the screen script stopped its helper with `pkill`, which OpenWrt's
BusyBox does not have (it has `pgrep` and `killall`). A check for commands the image lacks is in
`chkimg.sh` since then (8.2).

### 8.2 `build/chkimg.sh`

Run after `compose.sh`. It compares the composed root tree with the overlay and fails loudly:

- every file under the overlay's `usr/sbin`, `etc/hotplug.d` and `etc/init.d` is in the image, byte for byte
  the same, and executable;
- `vxlan.ko` and its load line are there;
- **no site settings and no Wi-Fi key folder are in the image** (`etc/fx/gateway.conf`, `etc/fx/wifi-keys`);
- every path that came from the overlay belongs to root;
- chronyd is installed, does not start by itself, and the time service has the port's hook.

It prints "image check: pass" when nothing is wrong.

### 8.3 Checks described above

- Symbol versions after every kernel build (2.7).
- `bpchk16.sh` and `bprepro16.sh` for the Wi-Fi modules (5.6).
- Re-signing the stock boot image and comparing bytes (3.2).
- `peek24.sh` for the 24.10 root (4.5).

## 9. Steps done by hand, with no script

A rebuild has to do these itself.

| Step | What is known |
|---|---|
| Cloning the kernel source and fetching the compiler | Sources as in 2.2 and 2.3. The commands were not kept |
| Checking out the pinned commit, putting the stock configuration in place | 2.2, 2.4 |
| The first comparison of the 47 stock modules' symbol versions | The method is in 2.7. The script was not kept |
| Packing and signing each vendor kernel image | The form is in 3.3. The exact lines were not kept |
| The pristine copy of the SMMU source file, if build 4 is skipped | 2.8 |
| `system-rfs.tgz`, `stock-sbin-wifi`, the 23.05.4 `wpad` binary | Named in 4.3. No script |
| The list of packages already in the image that `getipk.py` reads, and packing `ipk.tgz` | No script |
| Fetching the open firmware into `$W/build/fw-ath12k/` and running `fw2split.py` | A fetch script exists (`fwget.sh`, not in `build/`); the copy and the split were by hand |
| Applying patches 0003 to 0005 to the backports tree and collecting the modules | 5.8 |
| Building `fx-rmnet`, `fx-lcd`, `fx-speed`; copying the five image tools into the overlay (`fx-speed` is a bench tool and is not in the image) | 6 |
| The lists of stock service users for the overlay | 4.3 |

## 10. Purposes not recorded

Every place on this page where the scripts and notes do not say why:

| Where | What |
|---|---|
| 2.2 | Why the option `POWER_RESET_QCOM_REBOOT_REASON_BOOTPARAM` marks the right commit |
| 2.2 | What the earlier commit `07a63f271` was |
| 2.5 | `-d DEBUG_INFO_BTF` |
| 2.5 | `--set-str LOCALVERSION "-perf"`, when stock already has it |
| 2.5 | `KBUILD_BUILD_USER` and `KBUILD_BUILD_HOST` |
| 2.5 | The reason for resetting `MODULE_SIG_KEY` is our reading, not a written one |
| 4.2 | Why `procd-ujail` really failed |
| 4.2 | The three `ucode-mod-*` packages |
| 4.2 | The `ld-musl-aarch64.path` line |
| 4.4 | `-c 1446`, `-x lzo` and `-F` of `mkfs.ubifs` |
| 5.2 | `CERTIFICATION_ONUS`, the signed regulatory database switched off, `DEFAULT_PS`, the debug options |
| 5.3 | Deleting `select PCI_PWRCTRL_PWRSEQ` |
| 5.6 | The result of `bprepro16.sh` on the day |
| 7.3 | The empty built-in command line of the first-boot kernel |
| 8.1 | Each of the 22 switched-off shellcheck checks |
