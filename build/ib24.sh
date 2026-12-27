#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# ib24.sh: OpenWrt 24.10 image builder for armsr/armv8 (the same generic 64-bit ARM userland as the 23.05.4 one
# the image is composed from today), fetched from downloads.openwrt.org into ~/fx4200/ib24/ib. For the move of the
# userland to 24.10 (the Aeolus agent needs 24.10 or later). PC only; nothing here touches the router.
set -e
V=${1:-24.10.8}; D=$HOME/fx4200/ib24; mkdir -p $D; cd $D
U=https://downloads.openwrt.org/releases/$V/targets/armsr/armv8
curl -fsSL $U/sha256sums -o sha256sums.$V || { echo "no release $V at $U"; exit 1; }
F=$(grep -o 'openwrt-imagebuilder-[^ ]*x86_64\.tar\.[a-z]*' sha256sums.$V | head -1); echo "file: $F"
[ -s $F ] || curl -fSL --retry 3 $U/$F -o $F
grep " \*\?$F\$" sha256sums.$V | sed 's/\*//' | sha256sum -c - || { echo "STOP: $F does not match the release's checksum list"; exit 1; }
rm -rf ib; mkdir ib
case $F in *.zst) command -v zstd >/dev/null || sudo -n apt-get install -y -q zstd >/dev/null; tar --zstd -xf $F -C ib --strip-components=1;; *) tar -xf $F -C ib --strip-components=1;; esac
ls ib | tr '\n' ' '; echo; grep -m3 -E 'VERSION|REVISION' ib/.config 2>/dev/null; cat ib/repositories.conf 2>/dev/null | head -8
