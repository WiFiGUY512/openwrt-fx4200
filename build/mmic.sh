#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
W=${W:-$(cd "$(dirname "$0")/.." && pwd)}
# mmic.sh : the one kernel module of k3 the open Wi-Fi stack needs and the image lacks (CRYPTO_MICHAEL_MIC=m,
# used by ath12k for rx defragmentation) -> build/k3-mods/michael_mic.ko. Outside-module build, as vxlan.sh (LTO).
export PATH=$HOME/fx4200/clang/bin:$PATH
S=$HOME/fx4200/msm-5.15; O=$HOME/fx4200/out3; X=$HOME/fx4200/mmic-mod; LV=-HLA_2.27.1_OS_5.15.1.2_App_1.083.1.6_774-dirty
D=$W/build/k3-mods; mkdir -p $D
M="make -C $S O=$O ARCH=arm64 LLVM=1 LLVM_IAS=1 CROSS_COMPILE=aarch64-linux-gnu- -j16 LOCALVERSION=$LV KBUILD_BUILD_USER=openwrt KBUILD_BUILD_HOST=fx4200"
rm -rf $X; mkdir -p $X; cp $S/crypto/michael_mic.c $X/; printf 'obj-m += michael_mic.o\n' > $X/Makefile
$M M=$X modules > $HOME/fx4200/mmic.log 2>&1; echo "rc=$?"; grep -i -E "error|undefined" $HOME/fx4200/mmic.log | head -5
llvm-strip --strip-debug -o $D/michael_mic.ko $X/michael_mic.ko; ls -la $D | cut -c24-; modinfo $D/michael_mic.ko | grep -E "vermagic|depends|alias"
