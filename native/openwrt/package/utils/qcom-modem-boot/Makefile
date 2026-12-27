# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Christopher Griffin

include $(TOPDIR)/rules.mk

PKG_NAME:=qcom-modem-boot
PKG_RELEASE:=1

PKG_LICENSE:=GPL-2.0-or-later
PKG_FLAGS:=nonshared

include $(INCLUDE_DIR)/package.mk

define Package/qcom-modem-boot
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=Start the modem processor of Qualcomm modem platforms
  DEPENDS:=@TARGET_qualcommmdm +ubi-utils +kmod-qcom-ipa +tqftpserv
  PKGARCH:=all
endef

define Package/qcom-modem-boot/description
  Init script for the modem processor of Qualcomm SDX modem platforms. The
  firmware of the modem stays where the vendor put it, on a UBI volume of
  its own for each boot slot; the script makes that volume the place the
  kernel loads the firmware from, loads the IPA driver and starts the
  processor.
endef

define Build/Compile
endef

define Package/qcom-modem-boot/install
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/qcom-modem-boot.init $(1)/etc/init.d/qcom-modem-boot
endef

$(eval $(call BuildPackage,qcom-modem-boot))
