# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# bpget.sh : fetch the Linux wireless backports releases OpenWrt uses (from OpenWrt's source mirror) into ~/fx4200/bp
mkdir -p ~/fx4200/bp && cd ~/fx4200/bp && rm -f backports-.tar.xz
for v in ${@:-6.12.61 6.16}; do
	[ -s backports-$v.tar.xz ] || curl -s -m 300 -O https://sources.openwrt.org/backports-$v.tar.xz
	[ -d backports-$v ] || tar xf backports-$v.tar.xz
	echo "== $v: $(stat -c %s backports-$v.tar.xz) bytes sha256 $(sha256sum backports-$v.tar.xz | cut -c1-16)"
	cat backports-$v/versions | tr "\n" " "; echo
	grep -rn -E "requires|too old|KERNEL_VERSION\(|-lt " backports-$v/Makefile backports-$v/Makefile.real backports-$v/kconf/Makefile 2>/dev/null | head -4
	grep -n -B1 -A8 "^config ATH12K$" backports-$v/drivers/net/wireless/ath/ath12k/Kconfig | grep -E "depends|select" | tr "\n" "|"; echo
	ls backports-$v/drivers/bus 2>/dev/null | tr "\n" " "; ls backports-$v/net | tr "\n" " "; echo
done
