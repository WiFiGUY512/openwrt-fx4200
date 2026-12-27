#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
W=${W:-$(cd "$(dirname "$0")/.." && pwd)}
# compose24.sh: the same image as compose.sh, with the userland from OpenWrt 24.10 (wsl/ib24.sh fetches the image
# builder) and the packages the Aeolus agent asks for. Result: build/owrt24-rootfs.ubifs, root ~/fx4200/owrt-root24.
# A TRIAL build: built and looked at on the PC, never flashed or booted.
export FXIB=$HOME/fx4200/ib24/ib FXTAG=24
export FXXPKG="ucode-mod-fs ucode-mod-uci ucode-mod-ubus ucode-mod-uclient ucode-mod-math ucode-mod-log ucode-mod-digest ucode-mod-socket ucode-mod-struct wpad-mbedtls wifi-scripts usteer iw"
bash $W/wsl/compose.sh > /tmp/compose24.log 2>&1; echo "compose24 rc=$?"
tail -4 /tmp/compose24.log | cut -c1-200; grep -m8 -iE 'error|unknown package|cannot install|conflict' ~/fx4200/ib.log | cut -c1-200
