# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
mkdir -p ~/fx4200/ib && cd ~/fx4200/ib
U=https://downloads.openwrt.org/releases/23.05.4/targets/armsr/armv8
F=openwrt-imagebuilder-23.05.4-armsr-armv8.Linux-x86_64.tar.xz
[ -f $F ] || curl -fsSL -m 600 -O $U/$F
curl -fsSL -m 60 $U/sha256sums | grep "$F" | sha256sum -c - || { echo "STOP: $F does not match the release's checksum list"; exit 1; }
[ -d ib ] || { mkdir ib && tar -xJf $F -C ib --strip-components=1; }
ls ib | head -20; dpkg -l | grep -cE "^ii +(gawk|unzip|zstd|libncurses-dev|rsync|file|wget) "
