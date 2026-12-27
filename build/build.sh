# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# build.sh : build Image with stock config + our changes. Log in ~/fx4200/build.log
export PATH=$HOME/fx4200/clang/bin:$PATH
S=$HOME/fx4200/msm-5.15; O=$HOME/fx4200/out
M="make -C $S O=$O ARCH=arm64 LLVM=1 LLVM_IAS=1 CROSS_COMPILE=aarch64-linux-gnu- -j16"
cd $S
scripts/config --file $O/.config -d MODULE_SIG_FORCE -d LOCALVERSION_AUTO --set-str MODULE_SIG_KEY certs/signing_key.pem --set-str LOCALVERSION "-perf" -d DEBUG_INFO_BTF --set-str SYSTEM_TRUSTED_KEYS ""
$M olddefconfig >/dev/null
( time $M LOCALVERSION=-HLA_2.27.1_OS_5.15.1.2_App_1.083.1.6_774-dirty KBUILD_BUILD_USER=openwrt KBUILD_BUILD_HOST=fx4200 Image ) > $HOME/fx4200/build.log 2>&1
echo "rc=$?"; tail -5 $HOME/fx4200/build.log; ls -la $O/arch/arm64/boot/Image 2>/dev/null
