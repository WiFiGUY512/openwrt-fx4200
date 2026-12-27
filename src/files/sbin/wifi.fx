#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# /sbin/wifi on the FX4200: OpenWrt's own "wifi" on the open driver (kernel started with fxwifi=open),
# Qualcomm's on kernels that run Qualcomm's stack.
grep -qw fxwifi=open /proc/cmdline && exec /sbin/wifi.owrt "$@"
exec /sbin/wifi.qca "$@"
