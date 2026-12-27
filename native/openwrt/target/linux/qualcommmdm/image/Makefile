# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin

include $(TOPDIR)/rules.mk
include $(INCLUDE_DIR)/image.mk

# The boot loader of these SoCs (abl) starts an Android boot image, header version 2: kernel, then the
# device tree, each padded to the flash page.
define Build/qcom-abootimg
	$(TOPDIR)/target/linux/$(BOARD)/image/mkabootimg.py \
		--kernel $@ --dtb $(KDIR)/image-$(firstword $(DEVICE_DTS)).dtb \
		--pagesize $(PAGESIZE) --base $(KERNEL_LOADADDR) \
		--cmdline '$(CMDLINE)' --output $@.new
	mv $@.new $@
endef

define Device/Default
	PROFILES := Default
	DEVICE_DTS_DIR := $(DTS_DIR)/qcom
	KERNEL_LOADADDR := 0x80000000
	KERNEL_NAME := Image
	KERNEL := kernel-bin | qcom-abootimg
	KERNEL_INITRAMFS := kernel-bin | qcom-abootimg
	CMDLINE := rootwait
endef

include $(SUBTARGET).mk

$(eval $(call BuildImage))
