#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# getmain.sh: the same lab on OpenWrt's development snapshot. The snapshot image has no LuCI and uses apk, so this
# starts it once, adds LuCI from the snapshot's own feed, keeps that disk as base-main-luci.img, and starts run.sh on it.
# A snapshot changes daily: note the build it prints. Needs KVM, as run.sh does.
HERE=$(cd "$(dirname "$0")" && pwd); L=${L:-$HOME/lucilab}; mkdir -p $L; cd $L || exit 1
U=https://downloads.openwrt.org/snapshots/targets/x86/64; N=openwrt-x86-64-generic-ext4-combined.img.gz
if [ ! -s base-main.img ]; then
	wget -q -O main-$N $U/$N || { echo "FAIL fetch"; exit 1; }
	wget -q -O sha256sums-main $U/sha256sums || { echo "FAIL fetch list"; exit 1; }
	want=$(grep " \*$N\$" sha256sums-main | cut -d' ' -f1); have=$(sha256sum main-$N | cut -d' ' -f1)
	[ -n "$want" ] && [ "$want" = "$have" ] || { echo "FAIL checksum: list $want, file $have"; exit 1; }
	gunzip -c main-$N > base-main.img 2>/dev/null; [ -s base-main.img ] || { echo "FAIL unpack"; exit 1; }
	wget -q -O version-main.json $U/version.buildinfo 2>/dev/null; echo "fetched: $(stat -c %s base-main.img) bytes, build $(cat version-main.json 2>/dev/null)"
fi
# LuCI must be there before run.sh copies the pages in: start the VM once by hand, add LuCI, shut it down, keep the disk as the base
if [ ! -s base-main-luci.img ]; then
	pkill -f "lucilab/vm.img" 2>/dev/null; sleep 1; cp base-main.img vm.img
	qemu-system-x86_64 -enable-kvm -m 512 -smp 2 -display none -daemonize -pidfile vm.pid -drive file=$L/vm.img,format=raw,if=virtio \
	 -netdev user,id=n0,net=192.168.1.0/24,host=192.168.1.2,dhcpstart=192.168.1.50,hostfwd=tcp:127.0.0.1:2223-192.168.1.1:22 -device virtio-net-pci,netdev=n0 \
	 -netdev user,id=n1 -device virtio-net-pci,netdev=n1 -serial file:$L/serial-main.log 2>/dev/null
	S="ssh -q -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 -o PreferredAuthentications=none -p 2223 root@127.0.0.1"
	for i in $(seq 60); do $S true </dev/null 2>/dev/null && break; sleep 2; done
	$S 'grep DISTRIB_DESCRIPTION /etc/openwrt_release; for i in 1 2 3 4 5 6 7 8 9 10; do ping -c1 -W2 downloads.openwrt.org >/dev/null 2>&1 && break; sleep 2; done; apk update 2>&1 | tail -1; apk add luci 2>&1 | tail -2; ls /www/luci-static/resources/luci.js; sync' </dev/null 2>&1 | cut -c1-160
	$S 'poweroff' </dev/null 2>/dev/null; for i in $(seq 30); do kill -0 $(cat vm.pid) 2>/dev/null || break; sleep 1; done; pkill -f "lucilab/vm.img" 2>/dev/null; sleep 1
	cp vm.img base-main-luci.img; echo "base with LuCI kept: $(stat -c %s base-main-luci.img) bytes"
fi
export BASE=$L/base-main-luci.img
bash "$HERE/run.sh" > $L/runmain.log 2>&1 < /dev/null; tail -9 $L/runmain.log
