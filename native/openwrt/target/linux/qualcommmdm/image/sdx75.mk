# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin

define Device/inseego_fx4200
	DEVICE_VENDOR := Inseego
	DEVICE_MODEL := Wavemaker FX4200
	DEVICE_ALT0_VENDOR := Inseego
	DEVICE_ALT0_MODEL := FX4210
	SOC := sdx75
	DEVICE_DTS := sdx75-inseego-fx4200
	BLOCKSIZE := 256k
	PAGESIZE := 4096
	MKUBIFS_OPTS := -m $$(PAGESIZE) -e 253952 -c 1024
	KERNEL_SUFFIX := -boot.img
	IMAGES := boot.img rootfs.ubifs sysupgrade.bin
	IMAGE/boot.img := append-kernel
	IMAGE/sysupgrade.bin := sysupgrade-tar | append-metadata
	IMAGE/rootfs.ubifs := append-rootfs
	DEVICE_PACKAGES := kmod-ath12k ath12k-firmware-qcn9274 wpad-basic-mbedtls qcom-abslot \
		kmod-qrtr-smd kmod-rmnet kmod-qcom-ipa
endef
TARGET_DEVICES += inseego_fx4200
