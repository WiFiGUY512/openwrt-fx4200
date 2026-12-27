# OpenWrt on the Inseego Wavemaker FX4200

Notes, tools and patches from a port of OpenWrt to the Inseego Wavemaker FX4200 (hardware model FX4210), a 5G
router built on Qualcomm's SDX72 modem chip ("SDXPINN" in Qualcomm's trees, a sibling of the SDX75).

This is a knowledge dump first and a port second. Everything here was learned on one unit between 2026-12-23 and
2026-12-26. Where something was measured it says so; where it was only read or guessed it says that too.

**This is not an installable OpenWrt image.** The running port still depends on files copied from the unit's own
stock firmware (kernel modules, modem helper programs, the Wi-Fi board file). Those are not in this repository
and cannot be. See "What is not here" below.

## The device

| Part | What it is |
|---|---|
| SoC | Qualcomm SDX72 (Snapdragon X72, "SDXPINN"), 4 x Cortex-A55, runs under Qualcomm's Gunyah hypervisor |
| Memory | 1.5 GB RAM |
| Flash | Raw NAND, 4096-byte pages, 256 KB blocks, 56 partitions, all in A/B pairs, UBI on the last one |
| Cellular | 5G/LTE modem inside the SoC (no separate module), two physical SIM slots, GNSS receiver |
| Wi-Fi | Qualcomm QCN9274 hw2.0 on PCIe (PCI id 17cb:1109), 2x2, 2.4 GHz + 5 GHz, Wi-Fi 7, no 6 GHz |
| Ethernet | 2 x 2.5G (Synopsys XGMAC + QCA8081 PHY), 2 x 1G (Realtek RTL8168H on PCIe) |
| USB | USB-C data port (device mode), separate USB-C power port |
| Battery | 5050 mAh (datasheet), read through a board microcontroller |
| Front | 256 x 32 grey OLED screen, three status lights, a DISPLAY button |
| Antennas | Internal, plus external antenna ports selected by a physical slide switch |

Why it is interesting for OpenWrt:

- An SDX72 5G modem with 2.5G Ethernet and Wi-Fi 7 in one box, inexpensive second hand.
- The stock firmware is itself OpenWrt-based (ubus, netifd, procd), on a Qualcomm 5.15 kernel.
- The stock boot loader accepts a boot image signed with a sample key that Qualcomm publishes, so a custom
  kernel and root file system can run with no unlock and no boot loader write.
- A/B slots with a boot loader fallback counter give a real safety net: a bad system returns to the other slot.
- It has a battery, so it rides through power cuts, and a GNSS receiver that can give time.
- The Wi-Fi chip runs on the open `ath12k` driver.

## Status (2026-12-26)

| Area | State | Notes |
|---|---|---|
| Root on stock firmware | Works (2026-12-23) | Through the VPN profile path, needs an active WAN. See `docs/install.md` |
| Own boot image, no unlock | Works (2026-12-23) | Signed with Qualcomm's published LE sample key |
| OpenWrt 23.05.4 userland in slot b | Works | Image number ten ran an 8 hour soak clean (2026-12-25) |
| Kernel | Works | Own build of Qualcomm's public msm-5.15 at 5.15.153, with the stock kernel modules loaded |
| 2.5G Ethernet | Works on the vendor kernel | 2.35 Gbit/s both ways with iperf3 from the router |
| 1G LAN ports | Work | Vendor `r8168` module |
| USB device mode | Works | NCM network + ACM serial; a DIAG mode for Qualcomm PC tools |
| Wi-Fi, open ath12k | Works | Backports 6.16 on the 5.15 kernel, both bands, WPA3, 802.11be, managed by netifd |
| Wi-Fi extras | Partly | No 160 MHz on DFS channels, no MLO, placeholder MAC addresses, board file from the unit |
| Cellular data | Works (2026-12-25) | QMI over QRTR, IPA + rmnet, IPv4 and IPv6, 5G standalone. Needs closed Qualcomm helpers |
| 464XLAT on the router | Built, bench-proven | Not needed on the carrier tested: its modem side gives an IPv4 address |
| GNSS | Works | Satellites, time and position through our own tool. A first position took about 10 minutes of listening indoors from cold; nothing assists the receiver |
| NMEA for other programs | Works (2026-12-26) | The modem makes none, so the port makes GGA, RMC, GSA and GSV itself, on a local UDP port for gpsd. Read back correctly by gpsd 3.25 off the router |
| Signal history | Recorder works on the unit (2026-12-26); page checked off the unit | RSRP and SINR charts on the Cellular page: 3 hours, 24 hours, 31 days. The page was checked in real LuCI in a virtual router (23.05.4, 24.10.8 and the development snapshot) with made-up readings; nobody has looked at it on the unit yet |
| Data used | Counter works on the unit (2026-12-26); page checked off the unit | Per-day count of the cellular traffic kept through restarts, on the Cellular page against the plan's month and allowance. The page: as for the signal history |
| Text messages | Reading works; sending written, not yet tried | The SIM's and modem's messages, decoded by our own tool on the unit, on a page in LuCI with a send form (the page checked off the unit, as above) |
| Band choice | Works for the two changes tried on the unit (5G held on the band in use, and back, 2026-12-26); the other paths are tested off the unit only | Tick boxes on the Cellular page for every band the modem can use, which stock does not offer. A change is tried first and comes back by itself when no network is found on it. See `docs/bands.md` |
| Speed readings | Works on the unit (2026-12-26), page and tool; the fall-back to a second download server is tested off the unit only | A table on the Cellular page of what each band choice delivered at this spot (speed both ways, carriers used under load, signal), and a button that takes a reading. It costs plan data, so nothing measures by itself |
| Support file | Works (2026-12-26) | One readable file of logs, state and settings for whoever helps, with identities, position and keys hidden, and an optional password of the owner's own (plain AES-256 that `openssl` opens). See `docs/support-file.md` |
| GPS as a time source | Works (2026-12-26) | `gps` as one of OpenWrt's NTP server candidates, through chronyd, tested in a virtual router and then switched on on the unit: stratum 1 for the house, internet servers as fallback. How it holds over days is not yet known. See `docs/gps-and-time.md` |
| Front lights | Work | Plain AT commands to the board microcontroller |
| Front screen | Works | Own userspace driver over spidev. Seven pages: system, Wi-Fi (two), internet, cellular, data used, time and what keeps it (the last two since 2026-12-26, not yet seen on the glass by anyone). The letter tables were regenerated from a free font on 2026-12-26; that build has not run on the unit |
| Battery | Partly | Read-only state from the microcontroller; no current figure, run time unmeasured |
| Slot tool (free) | Partly | `qcom-abslot try b` proven on hardware; `confirm`, `bad`, `try a` untested |
| Whole-house gateway role | Works | In service since 2026-12-25; see `docs/gateway-role.md` |
| Wi-Fi on a VLAN, on a VXLAN tunnel, or routed straight out the cellular | In the source, proven in a virtual router (2026-12-27), not on a unit yet | Plain OpenWrt settings, placed by netifd; tunnels by OpenWrt's own `vxlan` package. See `docs/networks.md` |
| In-place sysupgrade | Not yet | The script says so in plain words; images are written from the other slot |
| OpenWrt 24.10 userland | Built, never booted | |
| Native kernel (6.18) | Builds, never booted | PCIe PHYs, Ethernet and IPA 6.0 drafted; see `docs/upstream-plan.md` |
| Dual SIM standby | Not tried | Firmware looks multi-SIM capable, switched off in the modem's settings |
| USB host mode, proximity sensors | Not started | Need drivers that are not in public source |

## How the pieces fit

```
stock boot loader chain (never written)
   |  verifies an Android boot image, picks slot a or b, counts failed starts
   v
slot a: stock firmware (kept as the way back)
slot b: boot_b   = our kernel build (vendor 5.15.153 source) + the stock device trees, signed
        rootfs_b = OpenWrt 23.05.4 userland (UBIFS volume)
                   + stock kernel modules (IPA, rmnet, r8168, ...)
                   + Qualcomm helper programs run through the stock C library (fx-stock)
                   + the scripts in src/files/ (fx-*)
   |
   +-- fx-hw        LAN driver, USB gadget, lights, screen pins            (start position 05)
   +-- fx-deadman   re-arms the boot loader's fallback counter or goes back (00)
   +-- fx-radio     runs fx-up behind a two-strike latch                    (96)
         fx-up:  modem helpers -> IPA modules -> modem processor -> ipacm
                 -> Wi-Fi (open ath12k, netifd) -> fx-datapath -> ifup wwan (proto qrtr)
```

The modem processor is started by Linux (remoteproc) from the firmware volume of the running slot. Everything
cellular then goes over QRTR: QMI for control, IPA and rmnet for data.

## Map of the documents

| File | What is in it |
|---|---|
| `docs/hardware.md` | Every part of the unit that was identified, with pins and addresses |
| `docs/boot-and-slots.md` | A/B slots, the fallback counter, the slot record format, what must never be written |
| `docs/cellular.md` | QRTR/QMI without vendor software, the IPA + rmnet data path and the settings that made it work, reading the radio, text messages |
| `docs/bands.md` | Choosing the bands the modem may use: the page, the trial before a change is kept, the QMI fields, what is not known yet |
| `docs/wifi.md` | The open ath12k path, what is still vendor, measured rates, known faults |
| `docs/gps-and-time.md` | QMI LOC on the SDX72, what the receiver hears, time quality |
| `docs/modem-diag.md` | DIAG, QPST-class tools and the modem's settings store, how they work |
| `docs/leds-screen.md` | The light microcontroller and the OLED panel |
| `docs/luci-pages.md` | The Cellular, GPS, Messages and Support file pages and the overview's block, how they keep outside text as text, how a page starts a long job, and how they are checked in a real LuCI |
| `docs/speed-readings.md` | Speed readings per band choice: how a reading is taken, what it costs, the server, why the router was its own limit and the fix |
| `docs/support-file.md` | The support file: what is in it, what is hidden, how a password works, how it was checked |
| `docs/networks.md` | Any Wi-Fi network on any network (a VLAN, a tunnel, straight out the cellular), any port as access or trunk: the settings, what was proven, what is missing |
| `docs/gateway-role.md` | Using the unit as a whole-house gateway |
| `docs/recovery.md` | Backups to take first, the ways back, and the ways that do not exist |
| `docs/install.md` | How OpenWrt got onto the unit |
| `docs/building.md` | How every piece is built: vendor kernel, boot image, root file system, the open Wi-Fi driver, the native kernel |
| `docs/upstream-plan.md` | The native kernel 6.18 port and the rules for upstream acceptance |
| `docs/open-questions.md` | Everything unexplained or untested |
| `docs/ideas.md` | Features this hardware makes possible |
| `src/tools/` | Our own C tools (QMI over QRTR without libqmi, rmnet set-up, screen, speed test) and the test set-ups (time source, NMEA, the LuCI lab) |
| `src/files/` | Our own scripts, init files and LuCI pages, as they sit in the root file system |
| `build/` | The scripts that build the running system, in order (`build/README.md`) |
| `src/patches-openwrt/` | Our one change to an OpenWrt file: the hook that lets `gps` be a time candidate |
| `src/patches-vendor-kernel/` | Our small patches to the vendor 5.15 kernel and to backports ath12k/mac80211 |
| `native/` | The native port: patches for Linux 6.18, board file, draft OpenWrt target, slot tool |
| `LICENSE` | The GNU General Public License, version 2 |
| `LICENSE-NOTE.md` | Which licence applies to which part, and why a few files differ |

## What is not here, on purpose

- No backups of the unit, no partition images, no calibration, no device identity.
- No firmware: no modem firmware, no Wi-Fi board file, no LAN chip firmware, no kernel modules.
- No Qualcomm or Inseego programs, libraries or configuration files. The scripts call some by path; you take
  them from your own unit.
- No signing key. The boot image signature is described; the key is Qualcomm's own published sample and is
  not redistributed here.
- No vendor device tree. The native board file is written on top of mainline's `sdx75-idp`.
- No built images and no compiled binaries of any kind.
- No contents of the modem's settings store. `docs/modem-diag.md` explains the mechanism only.
- No site details of the network the unit was tested on.

## Licence

Copyright (C) 2026 Christopher Griffin.

This repository is free software under the GNU General Public License, version 2 only (`LICENSE`), text and
code alike, except where a file names another licence itself: the board files are BSD-3-Clause like
mainline's, the screen's letter tables come from a font under the SIL Open Font License 1.1, and a few OpenWrt
package files are GPL-2.0-or-later. Patches carry the licence of the code they change. `LICENSE-NOTE.md` goes
through it part by part.

## How this was made

The work was done by the unit's owner with an AI coding assistant (Claude) doing most of the reading, building
and writing under the owner's direction. Kernel patches carry no sign-off tag: the owner reviews, signs and sends them
in person. See `native/UPSTREAM.md`.

Nothing here is endorsed by Inseego, Qualcomm or the OpenWrt project. Use it at your own risk: the unit has no
public recovery path for a damaged boot loader.
