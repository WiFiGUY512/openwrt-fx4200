# Tools (C)

Small programs written for this port. They have no dependencies beyond a C library and the kernel's headers,
and they run on the router.

| File | Builds | What it does |
|---|---|---|
| `fxq.h` | (header) | A minimal QMI client over QRTR: service lookup on the QRTR control port, request and answer framing, TLV helpers. No libqmi |
| `fxloc.c` | `fx-loc` | GNSS through the QMI location service: satellites, time, position, a clock comparison, a feed for chrony's SOCK reference clock, and NMEA sentences on a local port (made here, since this modem makes none). See `docs/gps-and-time.md` |
| `fxnmea.h` | (in `fx-loc`) | Makes NMEA 0183 sentences (GGA, RMC, GSA, GSV) from a position and a list of satellites given as plain figures. Knows nothing of the modem |
| `fxradio.c` | `fx-radio` | Reads the radio state from the QMI network access service and the kernel (carriers, cell, tower and sector, neighbours, traffic, heat), as JSON for the LuCI page. Reads only. See `docs/cellular.md` |
| `fxsms.c` | `fx-sms` | Text messages through the QMI message service: counts them, reads and decodes them (7-bit and 16-bit text, long messages in parts, senders that are names) as JSON for the LuCI page, and sends one (plain or 16-bit text, up to six parts). Reading changes nothing on the SIM. `tests/smstest.py` checks the decoder with made-up messages and the encoder by reading its output back |
| `fxband.c` | `fx-band` | Which bands the modem may use: reads what it can use and what it is allowed, and changes the allowed lists through the QMI network access service. A change is tried first and taken back when the modem finds no network on it, or when the router's helper (`src/files/usr/sbin/fx-band-after`) finds that no traffic passes; only then is it stored, if asked. The one tool here that changes a setting of the modem. See `docs/bands.md` |
| `bandlab/fakeq.h`, `bandlab/test.py`, `bandlab/build.sh` | (test) | A made-up modem in place of `fxq.h`, and about 75 cases against the real `fx-band` built on it, under the address and undefined-behaviour checkers. `build.sh` runs them and then builds for the router |
| `fxrmnet.c` | `fx-rmnet` | Sets up the kernel side of the modem's data path: the IPA driver's ioctl on `rmnet_ipa0`, and the rmnet link flags over netlink. See `docs/cellular.md` |
| `fxlcd.c`, `fxfont.h` | `fx-lcd` | Drives the front OLED through spidev (or the stock frame buffer driver), draws text and boxes, reads the DISPLAY button. See `docs/leds-screen.md` |
| `fxspeed.c` | `fx-speed` | A tiny TCP throughput endpoint for speed tests from a client |
| `fxfeed.h` | (header) | The rule for when a receiver's time may be handed to the time daemon: a reading far from the router's clock is held back until it has stayed the same for five minutes. Shared by `fx-loc` and the stand-in receiver, so the test exercises the real rule |
| `timelab/fakegps.c` | `fakegps` | A stand-in GNSS receiver for testing the chrony time source in a virtual router: it hands chronyd one sample a second over the SOCK interface, moved by an offset read from a file (or silent). Built for the test machine, not for the unit |
| `timelab/nmeatest.c` | `nmeatest` | Tests `fx-loc`'s NMEA paths without a modem: builds `fxloc.c` into itself and gives its report handler made-up position and satellite reports, and made-up sentences as a modem would hand them over (`nmeatest.sh` runs it) |
| `timelab/nmeagen.c`, `nmeagen.py` | `nmeagen` | Tests `fxnmea.h` alone: sentences for made-up reports, each checked and read back (`nmeagen.sh` runs both) |
| `timelab/gpsdtest.sh` | | Feeds the sentences to a real gpsd over UDP and compares gpsd's own JSON with what went in |
| `lucilab/run.sh`, `push.sh` | (test) | The port's LuCI pages in a real LuCI: a plain OpenWrt 23.05.4 under QEMU with the page, menu and access files as they are, the shell tools as they are and stand-ins with made-up figures (`lucilab/fixtures/`) for the tools that need the modem. `push.sh hostile` puts markup into every text that comes from outside. See `docs/luci-pages.md`, "Checking the pages" |
| `lucilab/get24.sh`, `getmain.sh` | (test) | The same lab on another base: a newer release (24.10.8 by default), or the development snapshot with LuCI added from its feed. The pages passed on 23.05.4, 24.10.8 and a snapshot of 2026-12-26 |
| `wifilab/run.sh`, `wifilab/cases.sh` | (test) | `fx-wifi-open`'s settings side without a radio: `check` and the hostapd files for made-up settings in the LuCI lab's virtual router, then the files are read by the hostapd build the unit runs, under `qemu-user`. 68 checks. See `docs/wifi.md` |
| `netlab/run.sh`, `netlab/inside.sh`, `netlab/stub-fx-wifi-open` | (test) | Where OpenWrt's netifd puts a Wi-Fi network of each kind (a bridge, a VLAN of a bridge, routed, a VXLAN tunnel by OpenWrt's own settings) with this port's Wi-Fi handler: real netifd in the LuCI lab's virtual router, stand-in interfaces for the radio. See `docs/networks.md` |
| `netlab/gateway.sh` | (test) | What `fx-gateway preview` writes for a made-up `gateway.conf`, read from its copy of the settings: tunnels as OpenWrt's `vxlan` sections, refused tunnel names, Wi-Fi lines and their options. Nothing is applied |
| `mkfont.py` | (generator) | Makes `fxfont.h`, the screen's letter tables, from Liberation Sans. See the notes below |
| `lucilab/audit.py` | | Lists the `E(...)` calls in the page files whose children are neither a list nor a plain string |
| `tests/usagetest.sh`, `tests/signaltest.sh` | (test) | The data count and the signal history keepers against made-up counters and readings: hour and day changes, a counter that starts again, a restart of the router, large counts, hours without a carrier, a clock set back, junk in the kept files, settings that are refused. Run on the router's own shell (BusyBox), where they are meant to work |
| `timelab/run.sh` | (test) | Boots a plain OpenWrt 23.05.4 x86 image under QEMU, installs chrony, `lib/fx/time.sh`, the sysntpd hook and the stand-in, and runs the cases: receiver right, one second wrong while followed, wrong at a fresh start, silent and back, no internet servers at all, chronyd missing, gps taken out. See `docs/gps-and-time.md` |

## Building

Static, for 64-bit ARM, so that the same binary runs under OpenWrt's C library and the stock one:

```
aarch64-linux-gnu-gcc -O2 -static -s -Wall -o fx-loc   fxloc.c   -lm
aarch64-linux-gnu-gcc -O2 -static -s -Wall -o fx-radio fxradio.c -lm
aarch64-linux-gnu-gcc -O2 -static -s -Wall -o fx-sms   fxsms.c   -lm
aarch64-linux-gnu-gcc -O2 -static -s -Wall -Wextra -o fx-band fxband.c
aarch64-linux-gnu-gcc -O2 -static -s -Wall -o fx-rmnet fxrmnet.c -lm
aarch64-linux-gnu-gcc -O2 -static -s -Wall -o fx-lcd   fxlcd.c   -lm
aarch64-linux-gnu-gcc -O2 -static -s -Wall -o fx-speed fxspeed.c -lm
```

On Debian or Ubuntu the compiler is in the package `gcc-aarch64-linux-gnu`. An OpenWrt SDK toolchain works as
well (drop `-static` if you build them as packages). The kernel headers must have `linux/qrtr.h` and
`linux/if_link.h` with the rmnet attributes (any recent set does).

Install them as `/usr/sbin/fx-loc` and so on; the scripts in `src/files/` call them by those names.
`fx-speed` is a bench tool: nothing in the image calls it and the image does not hold it.

## As OpenWrt packages

`native/openwrt/package/utils/qrtr-qmi-tools/` is a package for `fx-loc`, `fx-radio` and `fx-sms` (dynamic,
9 to 14 KB each, depending on `kmod-qrtr` only). It builds in OpenWrt main without a warning under
`-Wall -Wextra`; see `native/openwrt/README.md`.

## How the code was checked

| Check | Result (2026-12-26) |
|---|---|
| OpenWrt main's GCC 15.3 with the tree's hardening flags, `-Wall -Wextra` | `fxloc.c`, `fxradio.c`, `fxsms.c`: no warning |
| GCC 13 `-fanalyzer -Wall -Wextra -Wshadow -Wconversion -Wformat=2` | `fxloc.c`, `fxradio.c`, `fxsms.c`, `fxspeed.c`: no note. `fxrmnet.c`: ten notes, all from one macro written on one line (style) and three narrowing assignments of lengths that are small by construction. `fxlcd.c`: two notes (a path buffer shorter than the longest possible file name, a narrowing assignment of a 4-bit grey value). The last two files are left as they run on the unit: one sets up the data path and one drives a panel whose driver is unforgiving, and neither note is a fault |
| Address and undefined-behaviour sanitizers | the NMEA tests (`timelab/nmeatest.c`, `nmeagen.c`) and the band tests (`bandlab/test.py`) run under both |
| `fxband.c` | GCC 13 `-Wall -Wextra`: no warning, for this machine and for the router. Not yet built with OpenWrt main's compiler or as a package. `bandlab/build.sh` was run from this repository's copy (2026-12-26): the tests pass, and the binary it makes is byte for byte the one on the unit |

## Notes

- `fx-radio identity` prints the modem's IMEI. It is the only place in these tools that reads an identifier,
  and only on request. `fx-band` is the only one that changes a setting of the modem (the allowed band lists, nothing else), and never without being asked. `fx-sms count` and `fx-sms list` never print a message or a sender; `fx-sms show` does, for the router's own page. `fx-sms send` is the one command in these tools that sends something out under the SIM's number. `fx-loc watch` never prints a position; the status file (root only) and the NMEA hand-on (off unless a port is set, loopback only) are the two places a position goes.
- `fx-rmnet` uses ioctl numbers and flag values of Qualcomm's out-of-tree IPA driver for the 5.15 vendor
  kernel. They do not apply to mainline's IPA driver.
- `fxradio.c` has a small table `TOWER_BITS` of how many bits of a 5G cell identity number the tower, per
  carrier. It has one entry. Add yours.
- `fxfont.h` holds the screen's two letter tables and is generated: `python3 mkfont.py fxfont.h` makes it from
  Liberation Sans Bold (24 pixels) and Liberation Sans Regular (13 pixels), version 2.1.5 (the package
  `fonts-liberation` on Debian and Ubuntu; needs Python's Pillow). The tables are under the font's licence,
  the SIL Open Font License 1.1 (`LICENSE.OFL-1.1.txt`), not under the licence of the C files.
  `mkfont.py fxfont.h preview.png` also draws sample lines to look at. The tables the unit ran until
  2026-12-26 were made from two fonts of Microsoft Windows and are not published; the new ones have the same
  letter widths (the small one within a pixel a letter), so the pages keep their layout. The program built with
  the new tables has not run on the unit yet.
