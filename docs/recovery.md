# Recovery

What to save before changing anything, which ways back exist, and which do not.

The short form: **the stock slot is the recovery system.** As long as slot a is untouched and the boot loaders
are untouched, every mistake in slot b can be undone from slot a. There is no recovery below that.

## Backups to take first

Take these from the stock system, before the first write, and keep them off the router. They hold the unit's
identity and calibration: keep them private and never publish them.

| What | How | Why |
|---|---|---|
| All 56 flash partitions | `dd` from each `/dev/mtdNro`, with a SHA-256 taken on the router and compared after the copy | The only source of this unit's boot chain, modem firmware and calibration |
| Each volume of the `system` UBI device as its own image | Read each `/dev/ubi0_N` volume | A raw copy of a mounted, writable UBI changes while you read it (3 of 3984 blocks differed between two reads). Volume images are consistent |
| A file archive of `/data`, `/persist`, `/overlay`, `/cache` | `tar` | Easy to look into later |
| The modem's settings store `efs2` again, right before any modem experiment | Read it twice; the two hashes must agree | It changes in normal use, so the as-shipped copy goes stale |
| A readable dump of modem settings | QMI and AT queries: versions, band lists, mode preference, profiles, SIM slots | To see what an experiment changed. It holds identifiers: private |
| `recoveryinfo` before any slot experiment | `dd` | The slot record |
| `/etc/dropbear` and your own settings before each re-flash of the OpenWrt volume | `tar` | So host keys and settings survive the next image |

The full set is about 3 GB. Keep a second copy on another disk.

No modem firmware for this unit is published anywhere that could be verified. Your copies of `modem` and
`modem_b` are the only source.

## What can go wrong, and the way back

| Situation | Way back |
|---|---|
| OpenWrt in slot b does not start | Do nothing. After 7 failed starts the boot loader returns to slot a by itself (proven) |
| It starts but is not healthy 10 minutes after boot (no LAN address or no SSH service) | The dead-man service arms slot a and restarts (see `docs/boot-and-slots.md`) |
| It starts but is broken in some other way | `fx-abctl --set_active 0; reboot` to get to stock. From stock, write the root volume again and arm slot b |
| It hangs (no crash, no restart) | Adapter out, battery out. Repeated power cycles inside the first ten minutes use up the trial counter and end on stock |
| Our kernel is bad but the system is fine | From either system, write a known good boot image to `boot_b`, read back and compare. A boot image with Inseego's kernel and our command line is a useful spare |
| The modem or Wi-Fi bring-up crashes the unit at every boot | The bring-up latch skips it at the second failed start; the unit then comes up with LAN and SSH only |
| The stock slot's root file system is damaged | From OpenWrt: write your saved `rootfs_a` volume image with `ubiupdatevol`, and your saved `boot` partition |
| Modem settings or calibration damaged | Stop the modem, write your saved `efs2` back, read back and compare, restart. **Written down, not rehearsed** |
| Cellular side misbehaves after experiments | `fx-modem restart`, or a power cycle. Not the QMI "reset" mode: on this system it leaves the modem offline |
| SSH refuses connections but the unit pings | Seen once after starting several helper programs from one SSH command. LuCI's ubus endpoint still allowed a restart |
| Stock slot unreachable because its LAN range clashes with your network | Reach it over IPv6 link-local on a LAN port, or unplug its WAN. Stock uses 192.168.1.1/24 |

## Getting from stock back into OpenWrt, and the reverse

From OpenWrt to stock:

```
fx-abctl --set_active 0     # arm slot a
reboot
```

From stock to OpenWrt (over the SSH service you enabled on stock, see `docs/install.md`):

```
abctl --set_active 1
reboot
```

The stock system must not reach the internet while you work in it (`docs/boot-and-slots.md`, "The stock slot
can update itself").

## What cannot be fixed

- **The boot loader chain.** Nothing in this port writes it. If it is damaged, the unit needs Qualcomm's
  emergency download mode and a loader signed for this unit. The one published SDX7x loader that was found is
  signed under Qualcomm's test root; this unit's boot loader names a different Qualcomm root. If the unit
  enforces secure boot the loader will be refused. Whether it enforces it is unknown and was not probed.
- **A lost `efs2` with no backup.** Calibration is per unit.
- **Both slots broken at once.** Then nothing can write flash any more. Never work on both.
- **An empty slot record.** A write to `recoveryinfo` that is cut off leaves it empty; what the boot loader does
  then is not known.

## No serial console, no fastboot used

- No UART pads were located. The stock kernel runs with the console off.
- The boot loader has fastboot. How to enter it on this unit and whether it would flash anything while locked
  was not tested.
- The stock USB port offers no ADB, serial or DIAG.

So the only tools are the two Linux systems on the unit and the boot loader's own slot fallback. Plan every
step so that one of the two systems stays good.

## Tools worth having at hand

- An SSH key that both systems accept.
- A PC on a LAN port with a fixed address in the unit's LAN range, so that it works with either system.
- For the modem: Qualcomm's serial driver for the DIAG port and a DIAG tool (see `docs/modem-diag.md`).
- The open `edl` tool and loader collection were fetched for completeness. They are of no use on this unit
  until a matching loader exists.
