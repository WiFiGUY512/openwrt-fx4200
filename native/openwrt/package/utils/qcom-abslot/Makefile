# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Christopher Griffin

include $(TOPDIR)/rules.mk

PKG_NAME:=qcom-abslot
PKG_RELEASE:=1

PKG_LICENSE:=GPL-2.0-or-later
PKG_FLAGS:=nonshared

include $(INCLUDE_DIR)/package.mk

define Package/qcom-abslot
  SECTION:=utils
  CATEGORY:=Utilities
  SUBMENU:=Boot Loaders
  TITLE:=A/B boot slot record of Qualcomm modem platforms
  DEPENDS:=@TARGET_qualcommmdm
endef

define Package/qcom-abslot/description
  Reads and changes the record ("recoveryinfo") in which the boot loader of
  Qualcomm SDX modem platforms keeps the confirmed boot slot and the trial
  boot of the other one. Where the file /etc/qcom-abslot-ab exists, a system
  that reaches the end of its start confirms the slot it runs from; without
  the file nothing writes the record by itself.
endef

define Build/Compile
	$(TARGET_CC) $(TARGET_CFLAGS) -Wall -Wextra \
		-o $(PKG_BUILD_DIR)/qcom-abslot $(PKG_BUILD_DIR)/qcom-abslot.c \
		$(TARGET_LDFLAGS)
endef

define Package/qcom-abslot/install
	$(INSTALL_DIR) $(1)/usr/sbin $(1)/etc/init.d $(1)/lib/upgrade/keep.d
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/qcom-abslot $(1)/usr/sbin/
	$(INSTALL_BIN) ./files/qcom-abslot.init $(1)/etc/init.d/qcom-abslot
	$(INSTALL_DATA) ./files/qcom-abslot.keep $(1)/lib/upgrade/keep.d/qcom-abslot
endef

$(eval $(call BuildPackage,qcom-abslot))
