#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
W=${W:-$(cd "$(dirname "$0")/.." && pwd)}
# k3.sh : kernel k3 = k2 without the built-in 5.15 wireless stack (cfg80211/mac80211), so a newer stack with the open
# ath12k driver can be loaded as modules. Qualcomm's own Wi-Fi modules cannot load on k3. Separate output: ~/fx4200/out3.
export PATH=$HOME/fx4200/clang/bin:$PATH
S=$HOME/fx4200/msm-5.15; O=$HOME/fx4200/out3
LV=-HLA_2.27.1_OS_5.15.1.2_App_1.083.1.6_774-dirty
M="make -C $S O=$O ARCH=arm64 LLVM=1 LLVM_IAS=1 CROSS_COMPILE=aarch64-linux-gnu- -j16 LOCALVERSION=$LV KBUILD_BUILD_USER=openwrt KBUILD_BUILD_HOST=fx4200"
[ -d $O ] || cp -a $HOME/fx4200/out $O
cd $S
[ -f $HOME/fx4200/config.k2.keep ] || cp $HOME/fx4200/out/.config $HOME/fx4200/config.k2.keep; cp $HOME/fx4200/config.k2.keep $HOME/fx4200/config.k2
cp $HOME/fx4200/config.k2.keep $O/.config
# =m, not off: structure layouts that depend on these options stay as the stock modules (modem, IPA) expect, and
# the in-tree 5.15 modules are simply never loaded.
scripts/config --file $O/.config -m CFG80211 -m MAC80211 -m VXLAN -m CRYPTO_MICHAEL_MIC
$M olddefconfig >/dev/null
diff <(grep -v "^#" $HOME/fx4200/config.k2 | sort) <(grep -v "^#" $O/.config | sort) | grep '^[<>]' > $HOME/fx4200/k3.configdiff
( time $M Image modules_prepare ) > $HOME/fx4200/build3.log 2>&1
echo "rc=$?" >> $HOME/fx4200/build3.log
S1=$HOME/fx4200/out/vmlinux.symvers; S2=$O/vmlinux.symvers
echo "symvers: k2 $(wc -l < $S1) k3 $(wc -l < $S2); changed or gone in k3: $(join -j 2 -o 1.1,2.1 <(awk '{print $1,$2}' $S1 | sort -k2) <(awk '{print $1,$2}' $S2 | sort -k2) | awk '$1!=$2' | wc -l) changed" >> $HOME/fx4200/build3.log
cp $O/vmlinux.symvers $O/Module.symvers
cp $O/arch/arm64/boot/Image $W/build/Image-k3
