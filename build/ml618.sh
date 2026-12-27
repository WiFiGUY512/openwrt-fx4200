#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# ml618.sh: the native port on the kernel OpenWrt itself uses (6.18 long-term): fetch it, apply native/patches,
# add the board file, build Image + device tree, then run the kernel's own style check on the patches.
# PC only. Log: ~/fx4200/ml/build618.log
set -e; set -o pipefail
W=${W:-$(cd "$(dirname "$0")/.." && pwd)}; D=$HOME/fx4200/ml; cd $D
V=$(python3 -c "import json;print([r['version'] for r in json.load(open('releases.json'))['releases'] if r['version'].startswith('6.18.')][0])")
[ -s linux-$V.tar.xz ] || curl -fsSL --retry 3 https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-$V.tar.xz -o linux-$V.tar.xz
[ -d linux-$V ] || tar -xf linux-$V.tar.xz
rm -f linux618; ln -s linux-$V linux618; L=$D/linux618; O=$D/out618; cd $L; echo "kernel $V"
grep -c . arch/arm64/boot/dts/qcom/sdx75.dtsi; grep -c 'sdx75-nand\|sdx75-mpss-pas' arch/arm64/boot/dts/qcom/sdx75.dtsi
for p in $W/native/patches/*.diff; do
  if patch -p1 -R --dry-run -s -f < $p >/dev/null 2>&1; then echo "have $(basename $p)"; else patch -p1 -s -f < $p || { echo "STOP: $(basename $p) does not apply"; exit 1; }; echo "applied $(basename $p)"; fi
done
cp $W/native/sdx75-inseego-fx4200.dts arch/arm64/boot/dts/qcom/
grep -q 'sdx75-inseego-fx4200' arch/arm64/boot/dts/qcom/Makefile || sed -i '/sdx75-idp.dtb/a dtb-$(CONFIG_ARCH_QCOM)\t+= sdx75-inseego-fx4200.dtb' arch/arm64/boot/dts/qcom/Makefile
M="make -C $L O=$O ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j16"
[ -f $O/.config ] || $M defconfig > $D/build618.log 2>&1
$M qcom/sdx75-inseego-fx4200.dtb >> $D/build618.log 2>&1; echo "dtb rc=$?"
$M Image.gz >> $D/build618.log 2>&1; echo "Image rc=$?"
ls -la $O/arch/arm64/boot/Image.gz $O/arch/arm64/boot/dts/qcom/sdx75-inseego-fx4200.dtb | awk '{print $5,$NF}'
grep -E 'warning|error' $D/build618.log | grep -iE 'sdx75|qmp-pcie|fx4200' | head -5
echo "== checkpatch"; for p in $W/native/patches/*.diff; do ./scripts/checkpatch.pl --no-tree --ignore FILE_PATH_CHANGES,COMMIT_MESSAGE,MISSING_SIGN_OFF,EMAIL_SUBJECT $p 2>&1 | tail -3; done
./scripts/checkpatch.pl --no-tree -f arch/arm64/boot/dts/qcom/sdx75-inseego-fx4200.dts 2>&1 | tail -4
