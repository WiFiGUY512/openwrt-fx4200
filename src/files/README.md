# Image overlay (`files/`)

The files that go over a stock OpenWrt 23.05 root file system to make the system that runs on the unit today.
Shell scripts, netifd handlers, init scripts, LuCI views and nftables snippets, all written for this port.
This is the vendor-kernel system; the native port in `native/` does not use most of it.

It is not a complete image. See "What these files expect" below and `docs/install.md`.

## Map

| Area | Files |
|---|---|
| Boot order and safety | `etc/init.d/fx-deadman` (slot fallback), `etc/init.d/fx-hw` (LAN driver, USB gadget, lights, crash restart), `etc/init.d/fx-radio` (modem and Wi-Fi bring-up with its latch), `usr/sbin/fx-up`, `usr/sbin/fx-abctl`, `usr/sbin/fx-byname` |
| Modem start | `usr/sbin/fx-modem-helpers`, `fx-ipa-up`, `fx-modem-up`, `fx-modem`, `fx-data`, `fx-users`, `fx-stock` |
| Cellular data | `usr/sbin/fx-datapath`, `fx-qmi`, `fx-at`, `fx-cell`, `fx-cellwatch`, `fx-cellcheck`, `fx-control`, `fx-clat`, `fx-simtest`, `lib/netifd/proto/qrtr.sh`, `etc/hotplug.d/iface/45-fx-clat`, the `10-fx-clat.nft` snippets. `fx-wwan-up` is the first, superseded attempt |
| Wi-Fi | `usr/sbin/fx-wifi-open` (open driver), `fx-hostapd`, `lib/netifd/wireless/fxopen.sh` and `mac80211.sh`, `sbin/wifi.fx`; for Qualcomm's stack `fx-wifi-up`, `fx-wifi-bridge`, the `30-fx-wifi` hotplug hooks |
| Gateway role | `usr/sbin/fx-gateway`, `fx-gateway-auto`, `fx-tunnels`, `fx-ospf`, `fx-trial`, `etc/fx/gateway.conf.example` |
| Lights, screen, battery | `usr/sbin/fx-led`, `fx-ledd`, `fx-lcdd`, `fx-battery` |
| GNSS and time | `usr/sbin/fx-gps`, `lib/fx/time.sh` (GPS among the NTP candidates, through chronyd; NMEA for other programs on a local port) |
| Signal history | `usr/sbin/fx-signal` with `etc/init.d/fx-signal` (a reading a minute in memory, an hour's summary a line on flash), `www/luci-static/resources/view/fx/sighist.js` |
| Data used | `usr/sbin/fx-usage` with `etc/init.d/fx-usage` (a per-day count of the cellular traffic, kept through restarts), `www/luci-static/resources/view/fx/usage.js` with its access file |
| Page tag | `usr/sbin/fx-pagestamp` (gives LuCI's page files a new address tag after a page changes, so that browsers fetch them anew; `docs/luci-pages.md` says why) |
| Band choice | `usr/sbin/fx-band-after` (the router's side of a change: is the connection up, does it carry traffic afterwards, start it again after a take-back), `www/luci-static/resources/view/fx/bands.js` with its access file (the program `fx-band` is built from `src/tools/fxband.c`; `docs/bands.md`) |
| Speed readings | `usr/sbin/fx-speed` (takes a reading over the cellular connection and keeps it beside the band choice), `www/luci-static/resources/view/fx/speed.js` with its access file |
| Support file | `usr/sbin/fx-report`, `usr/sbin/fx-openssl` (calls the `openssl` command kept in `/opt/ossl`), `www/luci-static/resources/view/fx/report.js` with its menu and access files (`docs/support-file.md`) |
| Text messages | `www/luci-static/resources/view/fx/sms.js` with its menu and access files (the program `fx-sms` is built from `src/tools/fxsms.c`) |
| USB | `usr/sbin/fx-usb` |
| Tuning | `usr/sbin/fx-tune` (packet steering, interrupt spread), `etc/hotplug.d/net/20-fx-rps` (the same steering for the cellular data device, which appears after start-up), `etc/sysctl.d/20-fx-gateway.conf`, `etc/init.d/fx-queues` (the default queue type on ports that came up before the sysctl files were read) |
| LuCI | `www/luci-static/resources/view/fx/*.js` (`dom.js` is what all of them build their page with: text stays text), `www/luci-static/resources/view/status/include/12_cellular.js` (a block on LuCI's overview), `usr/share/luci/menu.d/*`, `usr/share/rpcd/acl.d/*` |
| First boot | `etc/uci-defaults/90-fx4200` |
| Upgrade | `lib/upgrade/platform.sh` (says that an in-place upgrade is not possible) |

## What was left out of this copy

| Left out | Why |
|---|---|
| `etc/dropbear/authorized_keys` | The owner's SSH public key |
| `etc/fx/stock-passwd`, `etc/fx/stock-group` | Lists of service users taken from the stock firmware. `fx-users` reads them; make your own from your unit |
| A Qualcomm configuration file for the file service (`etc/gpfspath_...xml`) | Marked proprietary by Qualcomm |
| `lib/firmware/rtl_nic/rtl8168h-2.fw` | Firmware blob. It is in linux-firmware |
| `etc/init.d/sysntpd` | OpenWrt's own init script with a two-line hook for `lib/fx/time.sh`. Not our file: the hook is the patch `src/patches-openwrt/sysntpd-gps-candidate.patch` against OpenWrt 23.05.4's `package/utils/busybox/files/sysntpd` |
| Compiled programs in `usr/sbin`: `fx-lcd`, `fx-loc`, `fx-radio`, `fx-rmnet`, `fx-sms` | Binaries. Their sources are in `src/tools/` |
| Compiled programs: `usr/sbin/ubiattach`, `usr/sbin/ubidetach`, `usr/bin/jool`, `usr/bin/jool_siit` | Binaries of other projects (mtd-utils, Jool). Install them from their own packages; the Jool tools must match the kernel modules' version |

## What was changed in this copy

These files differ from what runs on the owner's unit:

| File | Change |
|---|---|
| `etc/uci-defaults/90-fx4200` | The two fixed LAN MAC addresses are placeholders (`<LAN2-MAC>`, `<LAN3-MAC>`): the script will not work until you put addresses in. The LAN address is OpenWrt's default 192.168.1.1 |
| `usr/sbin/fx-wifi-open` | The fallback MAC address is the placeholder `02:00:00:00:00:01` |
| `usr/sbin/fx-trial` | A domain in the name test list is `example.com` |
| `usr/sbin/fx-tunnels` | Example addresses in comments are documentation addresses |
| `usr/sbin/fx-ledd`, `usr/sbin/fx-wifi-up` | Two comments reworded |

## What these files expect to find on the system

None of this is in the repository. Most of it comes from your own unit's stock firmware and cannot be shared.

| Path | What | From |
|---|---|---|
| `/lib/modules/` | The stock kernel modules, among them `ipa/`, `rmnet_core.ko`, `smem-mailbox`, `smcinvoke`, the vendor LAN driver, and `jool/` | Stock firmware |
| `/opt/fx/bin/abctl`, `/opt/fx/lib` | The stock slot tool and its libraries | Stock firmware |
| `/opt/fx/slib` | The stock C library and compiler runtime, for `fx-stock` | Stock firmware |
| `/usr/sbin/tftp_server`, `/usr/sbin/rmt_storage`, `/usr/bin/time_daemon`, `/usr/bin/diag-router`, `/usr/bin/ipacm` and friends, `/opt/nvtl/lib` | Qualcomm's helper programs and the libraries they need | Stock firmware |
| `/system`, `/persist`, `/data`, `/firmware` | Mount points and link trees those helpers expect | Made by the scripts; contents from the unit's own partitions, read-only |
| `/lib/firmware/ath12k/QCN9274/hw2.0/` | `firmware-2.bin`, `amss.bin`, `amss_dualmac.bin` from linux-firmware; `board.bin` and `regdb.bin` from the unit | linux-firmware and stock firmware |
| The backported ath12k module set, `michael_mic.ko`, `vxlan.ko` | Built against the same kernel | Own build |
| `/opt/qmi` | OpenWrt's `qmicli` with its libraries, kept apart | OpenWrt 23.05 packages |
| `/opt/ossl` | OpenWrt's `openssl` command with its libraries, kept apart (`openssl-util`, `libopenssl3`, `libopenssl-conf`) | OpenWrt 23.05 packages |
| `/opt/owrt-wpad24` | OpenWrt 24.10's `wpad-mbedtls` with its libraries | OpenWrt 24.10 packages |
| `/usr/sbin/fx-band`, `fx-lcd`, `fx-loc`, `fx-radio`, `fx-rmnet`, `fx-sms` | The tools in `src/tools/` | Own build |
| OpenWrt packages | Among them `coreutils-stty`, `wireless-regdb`, `bird2`, the ucode modules for nl80211, rtnl and uloop, LuCI | OpenWrt feeds |
| Kernel command line words | `fxow=1`, `fxk=N`, `fxwifi=open` | The signed boot image |

## Settings you must supply

- `/etc/config/network`: a cellular interface with `proto 'qrtr'` and your carrier's APN (`docs/cellular.md`).
- `/etc/fx/gateway.conf` if you use the gateway role (`docs/gateway-role.md`).
- Wi-Fi: the first start writes a configuration with a random key into a root-only file. Change it.
- A root password. SSH in this overlay allows password logins once one is set.

## Style

The scripts explain themselves in their header comments: what each word of the command does, what it never
does, and why. Tables near the top hold what is specific (device names, error codes and their retry pace,
light rules), so that another board is a table edit.
