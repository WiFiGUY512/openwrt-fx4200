#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# k5.sh : kernel k5 = k4 with the IOMMU change narrowed to PCI devices (the Wi-Fi chip). k4 let EVERY "atomic"
# group follow iommu.strict=0, the NAND controller among them, and on 2026-12-25 the router died twice with
# "Unhandled arm-smmu context fault from 1c98000.nand" (kernel BUG in arm_smmu_context_fault). Qualcomm's own
# drivers keep the strict mode they were written for; only the PCI Wi-Fi chip, driven by the open ath12k, gets
# the batched (flush-queue) mode that its speed needs. patches/0002-*.txt explains it.
export PATH=$HOME/fx4200/clang/bin:$PATH
S=$HOME/fx4200/msm-5.15; O=$HOME/fx4200/out3; W=${W:-$(cd "$(dirname "$0")/.." && pwd)}
LV=-HLA_2.27.1_OS_5.15.1.2_App_1.083.1.6_774-dirty
M="make -C $S O=$O ARCH=arm64 LLVM=1 LLVM_IAS=1 CROSS_COMPILE=aarch64-linux-gnu- -j16 LOCALVERSION=$LV KBUILD_BUILD_USER=openwrt KBUILD_BUILD_HOST=fx4200"
f=$S/drivers/iommu/arm/arm-smmu/arm-smmu-qcom.c
[ -f $f.fx-orig ] || { echo "no pristine copy of arm-smmu-qcom.c"; exit 1; }
cp $f.fx-orig $f
perl -0pi -e 's/(\tif \(!strcmp\(str, "atomic"\)\)\n)\t\treturn IOMMU_DOMAIN_DMA;/$1\t\treturn dev_is_pci(dev) ? 0 : IOMMU_DOMAIN_DMA;\t\/* fx: PCI (Wi-Fi) follows iommu.strict, the rest stays strict *\//' $f
grep -q "linux/pci.h" $f || perl -0pi -e 's/(#include <linux\/of_device.h>\n)/$1#include <linux\/pci.h>\n/' $f
grep -q "linux/pci.h" $f || sed -i '0,/^#include/s//#include <linux\/pci.h>\n#include/' $f
diff -u $f.fx-orig $f | tee $W/patches/0002-qcom-smmu-only-pci-follows-iommu-strict.diff | sed -n 1,24p
cp $O/vmlinux.symvers $HOME/fx4200/k4.symvers
( time $M Image ) > $HOME/fx4200/build5.log 2>&1; echo "rc=$?"; grep -E "error|warning: .*smmu" $HOME/fx4200/build5.log | head -5; tail -3 $HOME/fx4200/build5.log | head -1
echo "symbol versions changed vs k4: $(diff <(sort $HOME/fx4200/k4.symvers) <(sort $O/vmlinux.symvers) | grep -c '^[<>]')"
cp $O/vmlinux.symvers $O/Module.symvers
cp $O/arch/arm64/boot/Image $W/build/Image-k5; ls -la $W/build/Image-k5 | cut -c24-
