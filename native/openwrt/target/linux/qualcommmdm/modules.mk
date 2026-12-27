# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin

define KernelPackage/qcom-ipa
  SUBMENU:=$(NETWORK_DEVICES_MENU)
  TITLE:=Qualcomm IP Accelerator (IPA)
  DEPENDS:=@TARGET_qualcommmdm +kmod-qcom-qmi-helpers +kmod-qrtr-smd +kmod-rmnet
  KCONFIG:=CONFIG_QCOM_IPA
  FILES:=$(LINUX_DIR)/drivers/net/ipa/ipa.ko
endef

define KernelPackage/qcom-ipa/description
  Driver for the IP Accelerator of the Qualcomm modem platforms: the
  data path between the modem and Linux.
  Not loaded at the start of the system: qcom-modem-boot loads it right
  before it starts the modem.
endef

$(eval $(call KernelPackage,qcom-ipa))
