#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# owtarget.sh [STEP]: put the draft target (native/openwrt/target/linux/qualcommmdm) into the OpenWrt main work
# tree on the PC and build it. PC only; nothing goes to the router.
#   STEP = install   copy the target in, seed the kernel configuration, write .config            (seconds)
#          tools     download sources, build host tools and the cross compiler                    (long, once)
#          kconfig   let the kernel settle the target's configuration (config-6.18) and copy it back
#          kernel    build the kernel with our patches
#          image     build everything and the images
# The OpenWrt tree is expected at ~/fx4200/ow-main: a clone of openwrt.git (the draft was built at commit cf35f8e,
# kernel 6.18.68). The three upstream backports named in native/README.md are not in this repository: put them into
# native/openwrt/target/linux/qualcommmdm/patches-6.18/ as 0100 to 0102 first, or "kconfig" drops the watchdog option.
# Log: ~/fx4200/ow-main/fx-STEP.log
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin      # OpenWrt refuses a PATH with spaces (Windows folders)
W=${W:-$(cd "$(dirname "$0")/.." && pwd)}; O=$HOME/fx4200/ow-main; T=$O/target/linux/qualcommmdm
STEP=${1:-install}; cd $O || exit 1

install() {
	# a fresh copy each time (patch names change); the previous copy is moved aside, outside the tree
	mkdir -p $HOME/fx4200/ow-old; [ -d $T ] && mv $T $HOME/fx4200/ow-old/qualcommmdm.$(date +%s)
	mkdir -p $T; cp -a $W/native/openwrt/target/linux/qualcommmdm/. $T/; chmod +x $T/image/mkabootimg.py
	# our own packages (slot tool, modem start script, qrtr library, modem file service), same way
	for d in $W/native/openwrt/package/*/*/; do
		r=${d#$W/native/openwrt/}; r=${r%/}; P=$O/$r; [ -d $P ] && mv $P $HOME/fx4200/ow-old/$(basename $r).$(date +%s)
		mkdir -p $P; cp -a $d. $P/
	done
	# changes to OpenWrt's own files that the target needs (each one a patch to send with it); applied once
	for q in $W/native/openwrt/tree-patches/*.patch; do patch -p1 -N -r - --dry-run < $q >/dev/null 2>&1 && patch -p1 -N -r - < $q | tail -1; done
	if [ ! -s $W/native/openwrt/target/linux/qualcommmdm/config-6.18 ]; then
		# first seed: the nearest arm64 Qualcomm target's settings without its own chips, plus ours
		grep -vE 'IPQ|QCOM_PPE|QCA807|QCA808|NSS|AQUANTIA|F2FS|MMC|SDHCI|BLK_DEV_SD|SCSI|PHY_QCOM_(IPQ|UNIPHY|QUSB2|QMP_USB_LEGACY|M31)|MTD_SPI|SPI_QUP|QCOM_APCS|QCOM_CLK_APCS|IPQ_APSS|CLK_NSS|PCS_QCOM|MDIO_IPQ|ARM_QCOM_CPUFREQ_NVMEM|QCOM_CPR|RPM_SMD|QCOM_SMD_RPM|REGULATOR_QCOM_SMD|QCOM_WCNSS|BT_' target/linux/qualcommbe/config-6.18 > $T/config-6.18
		cat $W/native/openwrt/config-seed >> $T/config-6.18
	fi
	cat > .config <<-EOF
		CONFIG_TARGET_qualcommmdm=y
		CONFIG_TARGET_qualcommmdm_sdx75=y
		CONFIG_TARGET_qualcommmdm_sdx75_DEVICE_inseego_fx4200=y
		CONFIG_TARGET_ROOTFS_INITRAMFS=y
		CONFIG_TARGET_ROOTFS_UBIFS=y
		# CONFIG_TARGET_ROOTFS_SQUASHFS is not set
		CONFIG_PACKAGE_qcom-modem-boot=m
		CONFIG_PACKAGE_qrtr-utils=m
	EOF
	make defconfig 2>&1 | tail -3
	grep -E '^CONFIG_TARGET_(BOARD|SUBTARGET|PROFILE|ARCH_PACKAGES)=|^CONFIG_TARGET_ROOTFS_(UBIFS|INITRAMFS)=|^CONFIG_PACKAGE_(kmod-ath12k|kmod-r8169|wpad-basic-mbedtls|ath12k-firmware-qcn9274)=' .config
	ls $T $T/patches-6.18 | head -30
}
case $STEP in
install) install ;;
tools)   ( time make -j16 download tools/install toolchain/install ) > fx-tools.log 2>&1; echo "rc=$?"; tail -4 fx-tools.log ;;
kconfig) ( yes '' | make kernel_oldconfig ) > fx-kconfig.log 2>&1; echo "rc=$?"; tail -3 fx-kconfig.log
         cp $T/config-6.18 $W/native/openwrt/target/linux/qualcommmdm/config-6.18; wc -l $T/config-6.18 ;;
kernel)  ( time make -j16 target/linux/compile V=s ) > fx-kernel.log 2>&1; echo "rc=$?"; grep -nE 'rror |FAILED|Hunk|rejects|can.t find file' fx-kernel.log | head -20; tail -3 fx-kernel.log ;;
image)   ( time make -j16 ) > fx-image.log 2>&1; rc=$?; echo "rc=$rc"; [ $rc = 0 ] || make -j1 V=s > fx-image1.log 2>&1
         grep -nE 'rror |ERROR:|FAILED' fx-image*.log | head -20; ls -la bin/targets/qualcommmdm/sdx75/ 2>/dev/null | awk '{print $5,$NF}' ;;
esac
