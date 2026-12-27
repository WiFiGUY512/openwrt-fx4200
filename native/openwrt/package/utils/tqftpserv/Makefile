# SPDX-License-Identifier: GPL-2.0-or-later
# Copyright (C) 2026 Christopher Griffin

include $(TOPDIR)/rules.mk

PKG_NAME:=tqftpserv
PKG_VERSION:=1.3
PKG_RELEASE:=1

PKG_SOURCE:=$(PKG_NAME)-$(PKG_VERSION).tar.gz
PKG_SOURCE_URL:=https://codeload.github.com/linux-msm/tqftpserv/tar.gz/v$(PKG_VERSION)?
PKG_HASH:=87a3845e8f47b42f31d8aaad04c5e0707e391b3954d096aeff6f0a03467dc33f

PKG_LICENSE:=BSD-3-Clause
PKG_LICENSE_FILES:=LICENSE

PKG_INSTALL:=1

include $(INCLUDE_DIR)/package.mk
include $(INCLUDE_DIR)/meson.mk

define Package/tqftpserv
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=File server for the other processors of a Qualcomm chip
  URL:=https://github.com/linux-msm/tqftpserv
  DEPENDS:=+libqrtr
endef

define Package/tqftpserv/description
  TFTP server on AF_QIPCRTR sockets. The modem processor of a Qualcomm
  chip reads its configuration files through it, from beside its firmware
  below /lib/firmware, and keeps files of its own in /var/lib/tqftpserv.
endef

# The files it serves here are not compressed
MESON_ARGS += \
	-Dxz=disabled \
	-Dzstd=disabled

define Package/tqftpserv/install
	$(INSTALL_DIR) $(1)/usr/bin $(1)/etc/init.d
	$(INSTALL_BIN) $(PKG_INSTALL_DIR)/usr/bin/tqftpserv $(1)/usr/bin/
	$(INSTALL_BIN) ./files/tqftpserv.init $(1)/etc/init.d/tqftpserv
endef

$(eval $(call BuildPackage,tqftpserv))
