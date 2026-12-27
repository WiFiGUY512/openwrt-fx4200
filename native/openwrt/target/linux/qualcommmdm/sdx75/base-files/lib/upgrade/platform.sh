# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
PART_NAME=firmware
REQUIRE_IMAGE_METADATA=1

RAMFS_COPY_BIN='qcom-abslot'
RAMFS_COPY_DATA='/etc/qcom-abslot-ab'

# The flash of these boards is laid out in two slots by the boot loader: a kernel partition per slot
# ("boot", "boot_b") and a root file system volume per slot ("rootfs_a", "rootfs_b") in the UBI device on the
# "system" partition, which also holds volumes that are not ours (factory data among them). The boot loader
# names the root volume of the slot it started on the kernel command line.
#
# By default an upgrade replaces the kernel and the root volume of the running slot and touches nothing else,
# so that whatever the other slot holds (the vendor's system after a first install) stays as the way back.
#
# Where the file /etc/qcom-abslot-ab exists, an upgrade is written to the other slot instead and the boot
# loader is asked for a trial boot of it: it starts the new system a limited number of times and returns to
# the old one by itself unless the new system confirms the boot (/etc/init.d/qcom-abslot does). A write that
# fails leaves the running system as it was.
qcom_ab_root_volume() {
	local arg

	for arg in $(cat /proc/cmdline); do
		case "$arg" in
		root=ubi0:*)
			echo "${arg#root=ubi0:}"
			return 0
			;;
		esac
	done

	return 1
}

# qcom_ab_set_target <running root volume> <other slot: 0 or 1>
# sets CI_KERNPART, CI_ROOTPART and QCOM_AB_TRY (the slot to ask a trial boot of, empty for none)
qcom_ab_set_target() {
	local slot

	case "$1" in
	rootfs_a)
		slot=a
		;;
	rootfs_b)
		slot=b
		;;
	*)
		return 1
		;;
	esac

	QCOM_AB_TRY=
	if [ "$2" = 1 ]; then
		[ "$slot" = a ] && slot=b || slot=a
		QCOM_AB_TRY="$slot"
	fi

	CI_ROOTPART="rootfs_$slot"
	[ "$slot" = a ] && CI_KERNPART="boot" || CI_KERNPART="boot_b"
}

platform_check_image() {
	return 0
}

platform_do_upgrade() {
	local rootvol other=0

	case "$(board_name)" in
	inseego,fx4200)
		rootvol="$(qcom_ab_root_volume)" || {
			echo "cannot tell the running slot from the kernel command line"
			return 1
		}

		[ -e /etc/qcom-abslot-ab ] && other=1
		qcom_ab_set_target "$rootvol" "$other" || {
			echo "unexpected root volume $rootvol"
			return 1
		}

		CI_UBIPART="system"
		if [ -z "$QCOM_AB_TRY" ]; then
			nand_do_upgrade "$1"
			return
		fi

		# the slot record is written last: until then the boot loader still starts the running slot
		sync
		nand_do_flash_file "$1" && nand_do_restore_config && sync &&
			qcom-abslot try "$QCOM_AB_TRY" && {
			echo "sysupgrade successful, slot $QCOM_AB_TRY is on trial"
			umount -a
			reboot -f
		}
		nand_do_upgrade_failed
		;;
	*)
		default_do_upgrade "$1"
		;;
	esac
}
