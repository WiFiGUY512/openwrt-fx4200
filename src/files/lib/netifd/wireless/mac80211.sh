#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# wifi-device type "mac80211" on the FX4200: this port's handler (fxopen.sh -> fx-wifi-open), under the name
# OpenWrt, LuCI and iwinfo use for a radio on the kernel's open Wi-Fi stack.
FX_DRV=mac80211
. /lib/netifd/wireless/fxopen.sh
