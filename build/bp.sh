# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
W=${W:-$(cd "$(dirname "$0")/.." && pwd)}
# bp.sh [version] : build the newer wireless stack (cfg80211, mac80211) and the open ath12k driver from Linux
# backports as modules for kernel k3 (~/fx4200/out3). Log: ~/fx4200/bp.log. Output: build/ath12k-<version>/*.ko
export PATH=$HOME/fx4200/clang/bin:$PATH
V=${1:-6.12.61}; S=$HOME/fx4200/msm-5.15; O=$HOME/fx4200/out3; B=$HOME/fx4200/bp/backports-$V
LV=-HLA_2.27.1_OS_5.15.1.2_App_1.083.1.6_774-dirty
cat > $B/defconfigs/fx4200 <<'EOC'
CPTCFG_CFG80211=m
CPTCFG_CFG80211_DEFAULT_PS=y
CPTCFG_CFG80211_DEBUGFS=y
CPTCFG_CFG80211_CERTIFICATION_ONUS=y
# CPTCFG_CFG80211_REQUIRE_SIGNED_REGDB is not set
CPTCFG_MAC80211=m
CPTCFG_MAC80211_DEBUGFS=y
CPTCFG_WLAN=y
CPTCFG_WLAN_VENDOR_ATH=y
CPTCFG_ATH12K=m
CPTCFG_ATH12K_DEBUG=y
CPTCFG_ATH12K_DEBUGFS=y
EOC
M="make -C $B KLIB=$O KLIB_BUILD=$O ARCH=arm64 LLVM=1 LLVM_IAS=1 CROSS_COMPILE=aarch64-linux-gnu- LOCALVERSION=$LV -j16"
cd $B
( $M defconfig-fx4200 && grep -E "^CPTCFG_(CFG80211|MAC80211|ATH12K|MHI_BUS|QRTR|QRTR_MHI|QCOM_QMI_HELPERS|ATH_COMMON)=" .config | tr "\n" " " && echo && $M ) > $HOME/fx4200/bp.log 2>&1
echo "rc=$?"
grep -E "error:|Error |undefined!|too old|requires" $HOME/fx4200/bp.log | head -25 | cut -c1-260
tail -4 $HOME/fx4200/bp.log | cut -c1-200
K=$(find $B -name "*.ko" | sort); echo "$K" | sed "s|$B/||" | tr "\n" " "
[ -n "$K" ] && { D=$W/build/ath12k-$V; mkdir -p $D; cp $K $D/; ls -la $D | cut -c24-90; }
