#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
W=${W:-$(cd "$(dirname "$0")/.." && pwd)}
# build2.sh : kernel k2 = k1 + SPI_SPIDEV (userspace access to the front screen's SPI device). Log in ~/fx4200/build2.log
export PATH=$HOME/fx4200/clang/bin:$PATH
S=$HOME/fx4200/msm-5.15; O=$HOME/fx4200/out
M="make -C $S O=$O ARCH=arm64 LLVM=1 LLVM_IAS=1 CROSS_COMPILE=aarch64-linux-gnu- -j16"
cd $S
git -C $S rev-parse --short HEAD
cp $O/vmlinux.symvers $HOME/fx4200/k1.symvers 2>/dev/null || cp $O/Module.symvers $HOME/fx4200/k1.symvers
scripts/config --file $O/.config -e SPI_SPIDEV
$M olddefconfig >/dev/null
( time $M LOCALVERSION=-HLA_2.27.1_OS_5.15.1.2_App_1.083.1.6_774-dirty KBUILD_BUILD_USER=openwrt KBUILD_BUILD_HOST=fx4200 Image ) > $HOME/fx4200/build2.log 2>&1
echo "rc=$?"; tail -3 $HOME/fx4200/build2.log; ls -la $O/arch/arm64/boot/Image
grep -c SPI_SPIDEV=y $O/.config
S1=$HOME/fx4200/k1.symvers; S2=$O/vmlinux.symvers; [ -f $S2 ] || S2=$O/Module.symvers
echo "symvers changed lines: $(diff <(sort $S1) <(sort $S2) | grep -c '^[<>]')"
cp $O/arch/arm64/boot/Image $W/build/Image-k2
