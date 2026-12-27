# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Christopher Griffin

include $(TOPDIR)/rules.mk

PKG_NAME:=qrtr
PKG_VERSION:=1.2
PKG_RELEASE:=1

PKG_SOURCE:=$(PKG_NAME)-$(PKG_VERSION).tar.gz
PKG_SOURCE_URL:=https://codeload.github.com/linux-msm/qrtr/tar.gz/v$(PKG_VERSION)?
PKG_HASH:=7a82bf80246fe71287b13c66c0466208822e8337fcd4aaf302eee6c5fcb48a52

PKG_LICENSE:=BSD-3-Clause
PKG_LICENSE_FILES:=LICENSE

PKG_INSTALL:=1

include $(INCLUDE_DIR)/package.mk
include $(INCLUDE_DIR)/meson.mk

define Package/qrtr/Default
  URL:=https://github.com/linux-msm/qrtr
endef

define Package/libqrtr
  $(call Package/qrtr/Default)
  SECTION:=libs
  CATEGORY:=Libraries
  TITLE:=Qualcomm IPC router library
  DEPENDS:=+kmod-qrtr
  ABI_VERSION:=1
endef

define Package/libqrtr/description
  Library for programs that talk to the other processors of a Qualcomm
  chip (modem, Wi-Fi) over the kernel's AF_QIPCRTR sockets, with the QMI
  message encoding.
endef

define Package/qrtr-utils
  $(call Package/qrtr/Default)
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=Qualcomm IPC router tools
  DEPENDS:=+libqrtr
endef

define Package/qrtr-utils/description
  qrtr-lookup lists the services the other processors of a Qualcomm chip
  offer; qrtr-cfg sets the local node address.
endef

# The name service is part of the kernel since Linux 5.7
MESON_ARGS += \
	-Dqrtr-ns=disabled \
	-Dsystemd-service=disabled

define Build/InstallDev
	$(INSTALL_DIR) $(1)/usr/include
	$(CP) $(PKG_INSTALL_DIR)/usr/include/libqrtr.h $(1)/usr/include/
	$(INSTALL_DIR) $(1)/usr/lib
	$(CP) $(PKG_INSTALL_DIR)/usr/lib/libqrtr.so* $(1)/usr/lib/
	$(INSTALL_DIR) $(1)/usr/lib/pkgconfig
	$(CP) $(PKG_INSTALL_DIR)/usr/lib/pkgconfig/qrtr.pc $(1)/usr/lib/pkgconfig/
endef

define Package/libqrtr/install
	$(INSTALL_DIR) $(1)/usr/lib
	$(CP) $(PKG_INSTALL_DIR)/usr/lib/libqrtr.so.* $(1)/usr/lib/
endef

define Package/qrtr-utils/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) $(PKG_INSTALL_DIR)/usr/bin/qrtr-cfg $(1)/usr/bin/
	$(INSTALL_BIN) $(PKG_INSTALL_DIR)/usr/bin/qrtr-lookup $(1)/usr/bin/
endef

$(eval $(call BuildPackage,libqrtr))
$(eval $(call BuildPackage,qrtr-utils))
