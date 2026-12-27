# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
W=${W:-$(cd "$(dirname "$0")/.." && pwd)}
# vxlan.sh : build vxlan.ko for kernel k2 (VXLAN is in the source, switched off in Qualcomm's config). Log in ~/fx4200/vxlan.log
# Built as an outside module from a copy of drivers/net/vxlan: with LTO on, "make drivers/net/vxlan/vxlan.ko" has no rule
# for the .lto.o step. Needs the tree prepared with CONFIG_VXLAN=m (done here) and the kernel's symbol versions.
export PATH=$HOME/fx4200/clang/bin:$PATH
S=$HOME/fx4200/msm-5.15; O=$HOME/fx4200/out; X=$HOME/fx4200/vxlan-mod
LV=-HLA_2.27.1_OS_5.15.1.2_App_1.083.1.6_774-dirty
M="make -C $S O=$O ARCH=arm64 LLVM=1 LLVM_IAS=1 CROSS_COMPILE=aarch64-linux-gnu- -j16 LOCALVERSION=$LV KBUILD_BUILD_USER=openwrt KBUILD_BUILD_HOST=fx4200"
[ -f $HOME/fx4200/config.before-vxlan ] || cp $O/.config $HOME/fx4200/config.before-vxlan
cd $S; scripts/config --file $O/.config -m VXLAN; $M olddefconfig >/dev/null
[ -f $O/Module.symvers ] || cp $O/vmlinux.symvers $O/Module.symvers
rm -rf $X; mkdir -p $X; cp $S/drivers/net/vxlan/*.c $S/drivers/net/vxlan/*.h $X/ 2>/dev/null
printf 'obj-m += vxlan.o\nvxlan-objs := vxlan_core.o\n' > $X/Makefile
( $M modules_prepare && $M M=$X modules ) > $HOME/fx4200/vxlan.log 2>&1
echo "rc=$?"; grep -i -E "error|undefined|warning: \"" $HOME/fx4200/vxlan.log | head -8; tail -3 $HOME/fx4200/vxlan.log
[ -f $X/vxlan.ko ] && { ls -la $X/vxlan.ko; modinfo $X/vxlan.ko | grep -E "vermagic|depends"; cp $X/vxlan.ko $W/build/vxlan.ko; }
