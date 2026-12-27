# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# FX4200: an upgrade from inside the running system is not possible yet. The system volume (UBI rootfs_b) is
# mounted while OpenWrt runs, and the other slot still holds the maker's software, which is the way back.
# Say so in plain words instead of the generic "Unable to determine upgrade device". Settings backup and
# restore (sysupgrade -b / -r, LuCI "Backup") work as on any OpenWrt.
FX_NO_UPGRADE="The FX4200 cannot be upgraded from inside OpenWrt yet: its system volume is in use while it runs. A new image is written from the maker's slot (see the port's notes). Nothing was changed."
platform_check_image() { v "$FX_NO_UPGRADE"; echo "$FX_NO_UPGRADE" >&2; return 1; }
platform_do_upgrade() { v "$FX_NO_UPGRADE"; return 1; }
platform_copy_config() { :; }
