# How OpenWrt got onto the unit

This is a record of what was done to one unit on stock firmware HLA 2.27.1, written from the work notes. It is
not a tested installer and there is no image to download. Several steps depend on files taken from your own
unit that cannot be shared. Read `docs/recovery.md` and `docs/boot-and-slots.md` first.

What can go wrong: a unit with both slots broken, or a damaged boot loader, has no known recovery. Nothing here
writes a boot loader, and one slot stays stock throughout.

## Overview

1. Get a root shell on the stock firmware.
2. Back up everything.
3. Make root persistent on stock (an SSH service with your key).
4. Build a kernel boot image that the boot loader accepts.
5. Build an OpenWrt root file system with the unit's own modules and helpers.
6. Write both into slot b from the stock slot, arm a trial boot of slot b, restart.

Slot a stays stock and is the way back.

## Before you start

- **Keep the unit off the internet while it runs stock.** It updates itself unasked, and an update may close
  the way in. Give it a WAN that leads nowhere, or block the vendor's update host in DNS.
- Stock's LAN is 192.168.1.1/24 with a DHCP server. If your own network uses that range, keep the unit apart.
- Cable a PC to a LAN jack. Do not rely on USB networking as the only way in: a kernel test without Inseego's
  drivers loses USB.
- There is no power button. Have the battery cover off.

## 1. Root on stock

The stock web interface's administrator can do little: no file read, no settings store, no shell. It can upload
a file, and it can configure the built-in OpenVPN client.

The way in is an OpenVPN profile that carries a script hook. The stock VPN service accepts an uploaded profile
unchanged and runs OpenVPN as root, so a hook line in the profile (the one that normally checks the server's
certificate) runs a command of your choice as root. SELinux is in permissive mode on this firmware. The same
weakness was published earlier for the sibling models M2000 and M3200 by other people; it was found to work on
the FX4200 at this firmware.

What it needed in practice:

- The VPN refuses to start without an active WAN ("no WAN"). A WAN port with a DHCP lease on a dead-end network
  was enough, after the stock WAN monitor (which tests internet reachability) was switched off through the
  same administrator interface. Note the original setting and put it back.
- An OpenVPN server on your PC for the unit to connect to, with throwaway certificates. The unit's clock is
  unset, so certificate dates must cover it.
- The flow through the administrator API: upload the profile, set it as the OpenVPN client's settings, connect,
  read the state, and remove the profile afterwards. Wait about 12 seconds between a disconnect and the next
  connect.
- First command to run: start a temporary key-only SSH service from `/tmp`. From there on, work over SSH.

Rooted FX4200s were already being sold by a third party at this firmware version; how they do it is not
published.

## 2. Back up

Everything in `docs/recovery.md`, "Backups to take first". Do not go on without verified copies of all
partitions, kept off the unit.

## 3. Persistent root on stock

The stock firmware ships dropbear, disabled. Enable it key-only on a port of its own (2222 was used) in stock's
own dropbear configuration and add your public key. Stock keeps a writable `/etc` overlay per slot: write the
change for both slots.

Do not unmount `/etc/dropbear` on stock; that locked the temporary login out once.

From here on, stock is the recovery system: a place to stand while slot b is rewritten.

## 4. A boot image the boot loader accepts

See `docs/boot-and-slots.md` for the image format and the signature. In short: the boot loader checks boot
images against Qualcomm's public sample certificate, so an image signed with the matching public sample key is
accepted with no unlock.

Three kinds of boot image were used:

| Image | Kernel | Use |
|---|---|---|
| Stock kernel, re-signed, with extra command line words | Inseego's binary, unchanged | First OpenWrt boot; a spare to fall back on |
| Own build of Qualcomm's public 5.15 source | See below | What runs now |
| Mainline 6.18 with our patches | `native/` | Built, never booted |

A check worth doing before anything else: re-sign the **unmodified** stock boot image and compare the result
with the stock signatures. They were byte for byte equal on this unit. If they are not on yours, stop: your
boot loader trusts a different key.

### Own 5.15 kernel

- Source: Qualcomm's public `msm-5.15` tree on CodeLinaro, at the commit that carries 5.15.153 (the stock
  version). Compiler: the Android clang 14 prebuilt the stock kernel names.
- Configuration: the stock one, taken from the unit. Only Inseego's own options are missing from the public
  tree (their screen, LED, sensor and USB-C drivers).
- Changes: module signature enforcement off, the built-in trusted key list emptied, the version string set to
  the stock string so that stock modules match.
- Check: all 3604 symbol versions used by the 47 stock modules matched the build. That is what lets stock's
  modem, IPA and Ethernet modules load into it.
- Later builds added: spidev, cfg80211/mac80211 as modules, and the SMMU patch (see `docs/wifi.md` and
  `src/patches-vendor-kernel/`).
- The boot image reuses the two device trees from the stock boot image.

Build time was about 6.5 minutes on a 16-core PC. The `Image` is about 37.5 MB.

## 5. The root file system

Built with the official OpenWrt 23.05.4 ImageBuilder for `armsr/armv8` (generic 64-bit ARM), then extended:

- Base system and LuCI, plus what the scripts need (among them `coreutils-stty`, `wireless-regdb`, `bird2`,
  the ucode netlink modules).
- `procd-ujail` removed: jailed services crash-looped on this kernel. The cause is not settled (the first
  note blamed missing namespaces, a later look found the kernel has them; `docs/building.md` 4.2).
- The overlay in `src/files/`.
- From your own unit's stock firmware, not shareable and not in this repository:
  - `/lib/modules` (the 47 stock modules);
  - the slot tool and its libraries;
  - Qualcomm's modem helper programs with the stock C library and the libraries they need, kept in a tree of
    their own so that they do not mix with OpenWrt's;
  - the Wi-Fi board file and regulatory file;
  - the Realtek LAN firmware file;
  - the Jool kernel modules, if you want the router-side CLAT.
- Built by us: the tools in `src/tools/` (static), the out-of-tree `vxlan.ko`, the backported ath12k set, a
  `qmicli` with its own libraries in a private directory, hostapd from OpenWrt 24.10 in a private directory.

The image is a UBIFS for the `rootfs_b` volume:

```
mkfs.ubifs -m 4096 -e 253952 -c 1446 -x lzo -r <root tree> -o owrt-rootfs.ubifs
```

It came to about 72 to 76 MB.

The image's first-boot script (`src/files/etc/uci-defaults/90-fx4200`) sets up the LAN bridge over the three
LAN jacks and the USB network function, the WAN on the 2.5G jack, and SSH. In this repository's copy the LAN
address is OpenWrt's usual 192.168.1.1 and the two fixed LAN MAC addresses are placeholders: put your own in.

## 6. Writing slot b

From the stock system in slot a, with the unit off the internet. **Find the two targets by name first.** The
numbers below are this unit's; a write to the wrong UBI volume or partition destroys what was there.

```
# which UBI volume is rootfs_b, and which partition is boot_b?
ubinfo -a | grep -B5 'Name: *rootfs_b'      # "Volume ID: N" -> /dev/ubi0_N
grep '"boot_b"' /proc/mtd                    # mtd36 on this unit

# root file system into the rootfs_b volume (N from above; it was 1 here)
ubiupdatevol /dev/ubi0_N owrt-rootfs.ubifs

# kernel into boot_b
mtd -q write boot-own.img /dev/mtdN       # N from the grep above (36 here); then read back and compare checksums

# arm a trial boot of slot b and restart
abctl --set_active 1
reboot
```

If slot b does not come up, the boot loader returns to slot a after 7 tries. If it comes up, the dead-man
service keeps it there (see `docs/boot-and-slots.md`).

OpenWrt's `sysupgrade` cannot flash this layout. The image says so in plain words instead of trying
(`lib/upgrade/platform.sh`); saving and restoring settings works. Re-flashing means going back to stock and
repeating step 6. Save `/etc/dropbear` and your settings first.

## First boot

- SSH in on the LAN after about a minute. Set a root password before anything else.
- Wi-Fi makes its own first configuration with a random key written to a root-only file.
- The modem's radio stays off until a cellular interface with your carrier's APN exists
  (`docs/cellular.md`).

## What makes this not yet an installer

- It needs files from the unit's own stock firmware.
- It depends on a root method that the vendor can close.
- The boot image signing depends on a vendor sample key (see `docs/upstream-plan.md` for the open question).
- Re-flashing goes through the stock slot.
- The real MAC addresses are not read yet.

The native port in `native/` is the route to a proper image: its own kernel, no stock modules, open helpers.
It has not been booted.
