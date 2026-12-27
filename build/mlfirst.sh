#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# mlfirst.sh: the first-boot test kernel for the FX4200, PC only: 6.18 + native/patches + the board file in its
# first-boot form (native/sdx75-inseego-fx4200-firstboot.dts), a slim
# configuration (the boot partition takes about 53 MB; the stock configuration's image is 50 MB), everything the
# first boot needs built in, and the RAM disk native/boot/init inside the kernel. Result: build/native/Image,
# build/native/fx4200.dtb. Nothing is written to the router.
set -e
W=${W:-$(cd "$(dirname "$0")/.." && pwd)}; D=$HOME/fx4200/ml; L=$D/linux618; O=$D/out618fx; R=$D/initrd; mkdir -p $O $R $W/build/native
# RAM disk: OpenWrt 24.10's own BusyBox and C library (from the trial root), our init
B=$HOME/fx4200/owrt-root24
{ echo "dir /dev 0755 0 0"; echo "nod /dev/console 0600 0 0 c 5 1"; echo "nod /dev/null 0666 0 0 c 1 3"; echo "nod /dev/kmsg 0600 0 0 c 1 11"
  for d in /proc /sys /bin /sbin /lib /tmp /etc; do echo "dir $d 0755 0 0"; done
  echo "file /bin/busybox $B/bin/busybox 0755 0 0"; echo "file /lib/libc.so $(readlink -f $B/lib/libc.so 2>/dev/null || ls $B/lib/ld-musl-*.so.1) 0755 0 0"
  echo "slink /lib/ld-musl-aarch64.so.1 libc.so 0777 0 0"; [ -e $B/lib/libgcc_s.so.1 ] && echo "file /lib/libgcc_s.so.1 $B/lib/libgcc_s.so.1 0755 0 0"
  for a in sh mount sleep cat sed grep cut ls echo ln mkdir ifconfig reboot sync head tr basename readlink dmesg; do echo "slink /bin/$a busybox 0777 0 0"; done
  echo "file /init $W/native/boot/init 0755 0 0"; } > $R/list
M="make -C $L O=$O ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j16"
$M defconfig > $D/first.log 2>&1
C="$L/scripts/config --file $O/.config"
# other chip families and the big subsystems a router test does not need
for a in $(grep -oE '^CONFIG_ARCH_[A-Z0-9_]+=y' $O/.config | sed 's/CONFIG_//; s/=y//' | grep -v '^ARCH_QCOM$' | grep -E '^ARCH_(ACTIONS|AIROHA|SUNXI|ALPINE|APPLE|ARTPEC|AXIADO|BCM|BERLIN|BLAIZE|BST|CIX|EXYNOS|K3|LG1K|HISI|KEEMBAY|MEDIATEK|MESON|MMP|MVEBU|NXP|LAYERSCAPE|MXC|S32|MA35|NPCM|PENSANDO|REALTEK|RENESAS|ROCKCHIP|SEATTLE|INTEL_SOCFPGA|STM32|SYNQUACER|TEGRA|TESLA_FSD|SPRD|THUNDER|THUNDER2|UNIPHIER|VEXPRESS|VISCONTI|XGENE|ZYNQMP|SOPHGO|SPARX5|S5P|BITMAIN|LAYERSCAPE)'); do $C -d $a; done
for o in DRM FB SOUND MEDIA_SUPPORT BT NFC CAN HAMRADIO INPUT_TOUCHSCREEN INPUT_JOYSTICK IIO STAGING VIRTUALIZATION KVM XEN HIBERNATION SUSPEND BTRFS_FS XFS_FS F2FS_FS NFS_FS NFSD CIFS 9P_FS ACPI EFI SCSI ATA MD NVME_CORE BLK_DEV_NVME INFINIBAND WLAN_VENDOR_BROADCOM WLAN_VENDOR_MARVELL WLAN_VENDOR_TI WLAN_VENDOR_REALTEK WLAN_VENDOR_MEDIATEK WLAN_VENDOR_QUANTENNA WLAN_VENDOR_RSI WLAN_VENDOR_MICROCHIP NET_VENDOR_INTEL NET_VENDOR_MELLANOX NET_VENDOR_BROADCOM NET_VENDOR_HISILICON NET_VENDOR_MARVELL NET_VENDOR_FREESCALE NET_VENDOR_RENESAS NET_VENDOR_AMAZON NET_VENDOR_SAMSUNG NET_DSA USB_NET_DRIVERS VIDEO_DEV TYPEC HID_GENERIC DEBUG_INFO DEBUG_INFO_DWARF_TOOLCHAIN_DEFAULT MODULES; do $C -d $o; done
$C -e DEBUG_INFO_NONE
for o in PSTORE PSTORE_RAM PSTORE_CONSOLE PSTORE_PMSG PHY_QCOM_QMP_PCIE PHY_QCOM_QMP_USB PHY_SNPS_EUSB2 PHY_QCOM_EUSB2_REPEATER USB_CONFIGFS USB_CONFIGFS_NCM USB_LIBCOMPOSITE CONFIGFS_FS GUNYAH_WATCHDOG R8169 MTD_UBI UBIFS_FS PCIE_QCOM PCI_MSI NET_VENDOR_REALTEK DEVTMPFS BLK_DEV_INITRD WATCHDOG WATCHDOG_HANDLE_BOOT_ENABLED; do $C -e $o; done
$C --set-str INITRAMFS_SOURCE $R/list --set-str CMDLINE "" -d CMDLINE_FORCE
$M olddefconfig >> $D/first.log 2>&1
# The hypervisor's watchdog is the only thing that ends a hang without a hand on the battery. Its driver is not in
# 6.18: without the upstream backports (native/README.md, "Upstream backports") the option is dropped silently.
grep -q '^CONFIG_GUNYAH_WATCHDOG=y' $O/.config || { echo "STOP: this tree has no Gunyah watchdog driver. Apply the upstream backports first (native/README.md)."; exit 1; }
# the board file in its first-boot form: the parts whose drivers have never run stay switched off
cp $W/native/sdx75-inseego-fx4200.dts $W/native/sdx75-inseego-fx4200-firstboot.dts $L/arch/arm64/boot/dts/qcom/
$M Image qcom/sdx75-inseego-fx4200-firstboot.dtb >> $D/first.log 2>&1; echo "build rc=$?"
grep -E ' error|Error ' $D/first.log | head -5
cp $O/arch/arm64/boot/Image $W/build/native/Image; cp $O/arch/arm64/boot/dts/qcom/sdx75-inseego-fx4200-firstboot.dtb $W/build/native/fx4200.dtb; cp $O/.config $W/build/native/config
ls -la $W/build/native/ | awk 'NR>1{print $5,$NF}'
for c in PSTORE_RAM PSTORE_CONSOLE PSTORE_PMSG PHY_QCOM_QMP_PCIE PHY_SNPS_EUSB2 PHY_QCOM_EUSB2_REPEATER USB_CONFIGFS_NCM GUNYAH_WATCHDOG R8169 MTD_NAND_QCOM PCIE_QCOM MODULES ATH12K; do printf "%s=%s " $c "$(grep -E "^CONFIG_$c=" $O/.config | cut -d= -f2)"; done; echo
