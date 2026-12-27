# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin

include $(TOPDIR)/rules.mk

ARCH:=aarch64
BOARD:=qualcommmdm
BOARDNAME:=Qualcomm Snapdragon X modem SoCs
FEATURES:=nand ubifs fpu ramdisk
KERNELNAME:=Image
CPU_TYPE:=cortex-a53
SUBTARGETS:=sdx75

KERNEL_PATCHVER:=6.18

include $(INCLUDE_DIR)/target.mk

DEFAULT_PACKAGES += \
	kmod-usb3 kmod-usb-dwc3 kmod-usb-dwc3-qcom \
	kmod-r8169

$(eval $(call BuildTarget))
