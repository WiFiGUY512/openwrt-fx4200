#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# mlget.sh: mainline Linux for the "native" port (no Qualcomm vendor kernel): the newest stable release from
# kernel.org into ~/fx4200/ml/linux, and what it already has for this chip family (SDX75; the SDX72 is its sibling,
# both "sdxpinn" in Qualcomm's own tree). PC only.
set -e
D=$HOME/fx4200/ml; mkdir -p $D; cd $D
curl -fsSL https://www.kernel.org/releases.json -o releases.json
python3 - <<'EOP'
import json
j=json.load(open('releases.json'))
print('latest stable:', j['latest_stable']['version'])
for r in j['releases']:
    print(r['moniker'], r['version'], r['released']['isodate'], r.get('source') or '')
EOP
V=$(python3 -c "import json;print(json.load(open('releases.json'))['latest_stable']['version'])")
U=$(python3 -c "import json;j=json.load(open('releases.json'));print([r['source'] for r in j['releases'] if r['version']==j['latest_stable']['version']][0])")
F=$(basename $U); [ -s $F ] || curl -fSL --retry 3 $U -o $F
[ -d linux-$V ] || tar -xf $F
rm -f linux; ln -s linux-$V linux; cd linux
echo "== tree $V"; ls arch/arm64/boot/dts/qcom | grep -iE 'sdx|qcn|ipq9|ipq5' | tr '\n' ' '; echo
grep -c . arch/arm64/boot/dts/qcom/sdx75.dtsi; grep -oE 'compatible = "[^"]*sdx7[25][^"]*"' -r arch/arm64/boot/dts/qcom/sdx75*.dts* | sed 's/.*compatible = //' | sort -u | tr '\n' ' '; echo
echo "== drivers naming sdx75 / sdx72"; grep -rlE 'sdx75|sdx72' drivers Documentation/devicetree/bindings 2>/dev/null | sed 's|^|  |' | head -60
