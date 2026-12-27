# Lights and the front screen

## The three lights

The front lights are driven by a board microcontroller, not by GPIOs. Linux talks to it with plain AT commands
on `/dev/ttyHS0` at 115200 8N1. On stock the path is Inseego's light daemon, a microcontroller daemon and a
closed library. None of that is needed.

Before the first command on a kernel without Inseego's driver:

1. Drive the microcontroller's reset-hold line high (SoC pin 23).
2. Set the port: `stty -F /dev/ttyHS0 115200 raw -echo`. The default without Inseego's driver is 9600, and
   the microcontroller then answers nothing at all.

### Commands

| Command | Effect |
|---|---|
| `AT+LEDSIGNAL=<colour>,<on_ms>,<off_ms>` | The signal light |
| `AT+LEDWIFI=<colour>,<on_ms>,<off_ms>` | The Wi-Fi light |
| `AT+LEDBAT=<colour>,<on_ms>,<off_ms>` | The third light. Despite the name it is the **internet** light on stock |
| `AT+LEDWIFI?` (and the others with `?`) | Reads back, for example `+LEDWIFI:2,0,0` then `OK` |
| `AT+LEDOFF=1` | All off |
| `AT+VERSION?` | Microcontroller firmware version |

Colours: 0 off, 1 red, 2 green, 3 yellow, 4 blue, 5 magenta, 6 cyan, 7 white. On and off times of 0,0 mean
solid. There is no brightness or colour-mix command: eight fixed colours and blink timing are all there is.

The microcontroller also has reset, power-off and firmware-upgrade commands. Never send them.

The battery queries on the same port are listed in `docs/hardware.md`.

### What the stock firmware shows

Read from the stock light configuration:

| Light | Meaning |
|---|---|
| Wi-Fi | off = Wi-Fi off; white blinking = starting; green = on; red = error; blue = mesh pairing |
| Internet | white = Ethernet WAN; blue = 5G; green = LTE; red = no connection; yellow = update |
| Signal | blue, cyan, green, yellow, red = 5 down to 1 bars; white blinking = searching; red blinking = no SIM or no service |

Inseego's user guide prints the same scheme and adds the finer states: on the first light yellow steady is
"an update is there" and yellow blinking "an update is being installed", white blinking is start-up, red
steady a device fault and red blinking a failed update; on the Wi-Fi light blue steady means mesh is on and
blue blinking is pairing. The port has no update and no mesh state, so it never shows yellow on the first
light or blue on the Wi-Fi light. The guide's jack lights: green steady at 1000 Mbit/s, blinking with
traffic, off at 10 or 100; amber steady for a link without traffic.

### What the port shows

`fx-ledd` (`src/files/usr/sbin/fx-ledd`) follows the same rules with one change: where stock uses white the
port uses cyan, because colour 7 looks purple on this board. It is the only writer to the microcontroller,
polls every 10 seconds, and reads registration on its own AT channel. The RSRP thresholds for the bars
(-85, -95, -105, -115 dBm) are our own estimate; stock takes bars from Inseego's modem service.

`fx-led NAME COLOUR [ON OFF]` sets one light by hand.

## The screen

A 256 x 32 grey OLED. See `docs/hardware.md` for the panel and its pins.

### On the stock kernel (Inseego's driver)

- The driver gives `/dev/fb0`. It reports 256 x 32 at 16 bits per pixel with 768-byte lines. That is wrong for
  the glass: the real format is 4 bits per pixel, 128 bytes per row, 4096 bytes in all, at the start of the
  buffer.
- Writing to the frame buffer shows nothing. The panel only updates on a private ioctl, request number 0x9999,
  with a rectangle of four 32-bit values `{x, y, w, h}`.
- The device also has sysfs files under the SPI device: `on` (1 or 0 lights or blanks the panel),
  `orientation`, `pattern_update`.

**Trap.** A refresh with a rectangle the driver does not like (a height of 64 was sent once) returns an error
**and leaves the driver's lock held**. From then on every refresh and every open of `/dev/fb0` hangs in
uninterruptible sleep, and `reboot` hangs as well, with LAN and USB already down. Only removing power and
battery recovers. Rules that avoid it: only ever send the full rectangle `{0, 0, 256, 32}`, and let only one
process draw.

### On a kernel without Inseego's driver

The port's own kernel build has no screen driver, so `fx-lcd` drives the panel itself through spidev:

1. Kernel needs `CONFIG_SPI_SPIDEV=y`.
2. Unbind the device tree's `mifi_led` node from the GPIO LED driver. That node claims pin 74, which is really
   the panel's drive supply, and it blocks the SPI device's pins.
3. Set `driver_override` of `spi0.0` to `spidev` and bind it.
4. Power and reset by sysfs GPIO: logic supply on, reset low 10 ms then high, drive supply on.
5. Send the start-up command bytes (in `src/tools/fxlcd.c`; they are what the stock driver sends, read out of
   the stock kernel image), all with data/command low.
6. Send a frame: set the column and row window, then 4096 data bytes with data/command high, in chunks of at
   most 900 bytes. Command 0xAF switches the display on, 0xAE off.

This route has no lock and survives restarts cleanly. It was confirmed by eye and by a hands-off boot.

### The tool and the service

`fx-lcd` reads drawing commands on standard input, one per line, on a black screen:

```
B x y level text     28-pixel bold text
S x y level text     16-pixel text
R x y w h level      filled box          (level 0 to 15)
```

Also `fx-lcd raw` (4096 bytes on standard input), `fx-lcd on`, `fx-lcd off`, `fx-lcd info`, and `fx-lcd key`,
which waits for one press of the DISPLAY button.

`fx-lcdd` is the service: it cycles seven pages every 4 seconds:

| Page | First line | Second line |
|---|---|---|
| OpenWrt | the release, "on FX4200" | the host name |
| Wi-Fi | the network's name | how many are connected |
| Wi-Fi | 2.4 GHz: channel and clients | 5 GHz: channel and clients |
| Internet | Ethernet or Cellular | the address |
| Cellular | 5G or LTE, or "Internet works" / "NO internet" once a check has run | signal, or why not |
| Data | today's count over the cellular connection | the plan month so far, "of N GB" when an allowance is set |
| Time | day, date, hour and minute | what keeps the clock: "GPS, stratum 1", "time servers, str. N", or "no time source yet" |

The Data page asks `fx-usage brief` (one line: today's bytes, the month's, the allowance), the Time page asks
the time daemon. Both pages are on the unit since 2026-12-26; their texts were checked in a virtual router with
a stand-in for the screen tool (longest line 22 characters, which is what fits), and on the unit only by
working the same texts out in a shell, since nobody was in front of the screen that night.

The DISPLAY button toggles the screen. It goes off by itself after 10 minutes (600 seconds). That was seen on
the unit in the service's own record on 2026-12-26: the screen came on at second 5344 of the router's run, the
record still said "on" when it was read at second 5844, and it said "off" when read at second 6022 (the timer
ran out at 5944). Nobody watched the glass.

At a stop the service ends its button watcher and the `fx-lcd key` that watcher waits on. It used to call
`pkill` for that, which OpenWrt's BusyBox does not have, so every stop left one `fx-lcd key` behind; now it
asks for the watcher's child by its parent (`pgrep -P`).

The letters are two tables in `src/tools/fxfont.h` (28 rows for the word on the left, 16 for the two lines),
generated from Liberation Sans by `src/tools/mkfont.py`; `src/tools/README.md` says how and under which
licence. The tables on the unit today are older ones with the same letter widths, made from other fonts.

### Not done

- A proper kernel driver for the panel (a small SSD1362-style DRM or fbtft driver would do).
- An LED class driver for the microcontroller (a serdev driver), so that OpenWrt's normal LED configuration
  could be used.
- Blinking on client activity.
