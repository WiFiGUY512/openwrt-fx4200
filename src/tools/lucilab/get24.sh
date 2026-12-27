#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# get24.sh [VERSION]: fetch the plain OpenWrt x86 image of another release from downloads.openwrt.org, check it against
# the release's own checksum list, and unpack it beside the lab. Then:  BASE=$HOME/lucilab/base-VERSION.img ./run.sh
V=${1:-24.10.8}; L=${L:-$HOME/lucilab}; mkdir -p $L; cd $L || exit 1
U=https://downloads.openwrt.org/releases/$V/targets/x86/64; N=openwrt-$V-x86-64-generic-ext4-combined.img.gz
[ -s base-$V.img ] && { echo "already here: $L/base-$V.img"; exit 0; }
wget -q -O $N $U/$N || { echo "FAIL could not fetch $N"; exit 1; }
wget -q -O sha256sums-$V $U/sha256sums || { echo "FAIL could not fetch the checksum list"; exit 1; }
want=$(grep " \*$N\$" sha256sums-$V | cut -d' ' -f1); have=$(sha256sum $N | cut -d' ' -f1)
[ -n "$want" ] && [ "$want" = "$have" ] || { echo "FAIL checksum: list says $want, file is $have"; exit 1; }
gunzip -c $N > base-$V.img 2>/dev/null; [ -s base-$V.img ] || { echo "FAIL unpacking"; exit 1; }   # gunzip warns about the padding after the image
echo "ok: $L/base-$V.img, $(stat -c %s base-$V.img) bytes, checksum as listed"
