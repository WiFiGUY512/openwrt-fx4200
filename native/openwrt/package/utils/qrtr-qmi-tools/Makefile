# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin

include $(TOPDIR)/rules.mk

PKG_NAME:=qrtr-qmi-tools
PKG_RELEASE:=1

# The sources are this repository's src/tools (kept in one place only). Before building, copy
# fxloc.c fxradio.c fxsms.c fxq.h fxfeed.h fxnmea.h from there into ./src (see ../../../README.md, "The QMI tools as packages").

include $(INCLUDE_DIR)/package.mk

define Package/qrtr-qmi-tools/Default
  SECTION:=utils
  CATEGORY:=Utilities
  SUBMENU:=Telephony
  DEPENDS:=+kmod-qrtr
endef

define Package/fx-loc
  $(call Package/qrtr-qmi-tools/Default)
  TITLE:=GNSS through the QMI location service over QRTR
endef

define Package/fx-loc/description
  A small client of the location service of Qualcomm modem chips whose modem
  is reached over QRTR (no USB or MHI control channel, no libqmi). Prints what
  the receiver hears, compares its time with the system clock, feeds chrony's
  SOCK reference clock, and sends NMEA 0183 sentences to a local UDP port for
  gpsd. Where the modem makes no sentences it makes them from the reports.
endef

define Package/fx-radio
  $(call Package/qrtr-qmi-tools/Default)
  TITLE:=Radio state through the QMI network access service over QRTR
endef

define Package/fx-radio/description
  Reads carriers, bands, signal figures, the serving cell and its neighbours
  from the modem and prints them as JSON. Reads only.
endef

define Package/fx-sms
  $(call Package/qrtr-qmi-tools/Default)
  TITLE:=Text messages through the QMI message service over QRTR
endef

define Package/fx-sms/description
  Lists, reads and decodes the text messages the SIM and the modem hold, as
  JSON, and sends one. Decodes and encodes the messages itself.
endef

TARGET_CFLAGS += -Wall -Wextra

define Build/Compile
	$(TARGET_CC) $(TARGET_CFLAGS) -o $(PKG_BUILD_DIR)/fx-loc   $(PKG_BUILD_DIR)/fxloc.c   $(TARGET_LDFLAGS) -lm
	$(TARGET_CC) $(TARGET_CFLAGS) -o $(PKG_BUILD_DIR)/fx-radio $(PKG_BUILD_DIR)/fxradio.c $(TARGET_LDFLAGS) -lm
	$(TARGET_CC) $(TARGET_CFLAGS) -o $(PKG_BUILD_DIR)/fx-sms   $(PKG_BUILD_DIR)/fxsms.c   $(TARGET_LDFLAGS) -lm
endef

define Package/fx-loc/install
	$(INSTALL_DIR) $(1)/usr/sbin
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/fx-loc $(1)/usr/sbin/
endef

define Package/fx-radio/install
	$(INSTALL_DIR) $(1)/usr/sbin
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/fx-radio $(1)/usr/sbin/
endef

define Package/fx-sms/install
	$(INSTALL_DIR) $(1)/usr/sbin
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/fx-sms $(1)/usr/sbin/
endef

$(eval $(call BuildPackage,fx-loc))
$(eval $(call BuildPackage,fx-radio))
$(eval $(call BuildPackage,fx-sms))
