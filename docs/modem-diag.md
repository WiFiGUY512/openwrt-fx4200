# Modem diagnostics: DIAG, PC tools and the settings store

How the modem's diagnostic side works on this unit and what tools exist. This page describes mechanisms only.
It contains no setting values from any unit, and none should be added: a modem's settings store holds its
identity and calibration.

Everything here was done on the owner's own unit. Changing a modem's identity is illegal in many places and is
not what this is for.

## Where DIAG lives on this platform

There is no kernel DIAG character device. DIAG is a userspace program from Qualcomm, `diag-router`, part of the
stock firmware:

- towards the modem it speaks over QRTR;
- towards a PC it uses a USB function made with functionfs (`ffs.diag`);
- it also has a TCP mode and a UART mode. Neither was tried.

The modem waits for `diag-router` among its helper programs at start, so the port runs it anyway (through the
stock C library, see `docs/cellular.md`).

## Getting a DIAG port on USB

`fx-usb` (`src/files/usr/sbin/fx-usb`) rebinds the USB gadget at run time. A restart returns to normal.

| Command | USB identity | For |
|---|---|---|
| `fx-usb normal` | 1d6b:0104, NCM network + ACM serial | Everyday use |
| `fx-usb diag` | 05c6:9004, DIAG + ACM serial | Qualcomm's PC tools |
| `fx-usb diagraw` | 05c6:900e, DIAG only | Your own scripts |
| `fx-usb status` | | What is bound now |

Why two DIAG identities: 05c6:900e is also what the chip shows when it has crashed into memory-dump mode.
Qualcomm's PC service saw the unit under that id, listed it as crashed and sent no DIAG at all. Under
05c6:9004 the same service reports the chip by name, in normal state, with the DIAG protocol. But that service
then holds the serial port, so your own scripts get no answers on it. For own scripts use `diagraw`, which the
PC service leaves alone.

On Windows the port needs Qualcomm's "HS-USB Diagnostics" serial driver. A Microsoft-signed copy is in the
Microsoft Update Catalog; its `qcser.inf` matches both ids. It was taken from there, not from a driver site.

One quirk of the stock `diag-router`: it drops a USB buffer that begins with the frame flag byte 0x7e. Send
frames with a trailing flag only.

Proof that the path works end to end: a read-only version request over the port returned the modem's build
date and build name.

## PC tools

- **Qualcomm's own (QUTS, PCAT, and the QPST/QXDM family).** Installed through Qualcomm's software centre,
  which asks you to accept a licence agreement. On the free tier a full settings backup (xQCN) was refused by
  licence. QUTS has a programming interface (Thrift) for reading items.
- **Open source**: `QCSuper` (DIAG capture), `edl` and its loader collection (emergency download mode). They
  were fetched for the recovery kit. No emergency-download loader that this unit would accept is known (see
  `docs/recovery.md`).
- **Our own scripts** (not in this repository, see the end of this page): a read-only walk of the whole store
  over DIAG, an offline decoder for a raw copy of the store, and a small browser page to look at and change
  single items with an undo log.

## The settings store (EFS)

The modem keeps its settings in the `efs2` flash partition: NV items, band and carrier settings, RF
calibration. On NAND the modem reads and writes that partition itself. Linux never mounts it.

### Over DIAG

The store is reachable through DIAG's file system subsystem (subsystem 19): open directory, read directory,
open, read, write, close, unlink.

Findings on this unit's firmware:

- **Reading needs no service code.** A plain open and read works on item files. The whole tree could be walked
  read-only; it held about two thousand files.
- **Writing needs no service code or unlock either.** Open for writing, write, close changes an item in place.
  Creating and deleting files work too. A changed test item survived a restart of the router.
- So the only protection of the store on this firmware is not having a DIAG port. Stock does not expose one.

That makes care the user's job:

- Take a fresh copy of the `efs2` partition before any write (read it twice, the two hashes must agree).
- Change one item at a time and keep a log of old and new values, so each change can be undone.
- Refuse, in your own tool, any path that holds identity or secure storage. Ours kept a table of such paths
  and would not write them.

### Offline

A raw copy of `efs2` can be decoded on a PC. The entries are plain: a key length, a value length, a key made of
a type letter, the directory's inode and the name, then the value. Small items sit inline; about 400 larger
ones on this unit are kept as separate files in the store and were not decoded. An offline decode cannot tell
a live entry from a stale copy of it, so it is for looking, not for conclusions.

### What lives there that matters to a port

Names only:

- The unit's real Ethernet and Wi-Fi MAC addresses are NV items. On stock, an Inseego program reads them at
  boot. Reading them under OpenWrt is still to do.
- The profile (APN) list and the attach profile.
- The single SIM or dual SIM device mode, under the `mmode` item directory. The firmware carries the items of
  a multi-SIM build (per-subscription copies, dual-standby band tables).
- Band and mode preferences.

The modem's PDC carrier configuration list is empty on this unit, and stock does not use PDC.

## Restarting the modem after a change

- `fx-modem restart` restarts only the modem processor (see `docs/cellular.md`). Item changes tested this way
  were in effect afterwards.
- The QMI "reset" operating mode does not restart the modem on this system.
- `fx-modem status` and `fx-modem copy` report state and take a copy of the store.

## Putting the store back

The way back after a bad write is the saved partition copy: stop the modem, write the `efs2` copy to its
partition, read back and compare, restart. This was written down and **not rehearsed**. See `docs/recovery.md`.

## Why the tools are not here

The store walker, the offline decoder and the browser tool are the owner's own code, but they were written
against one unit's store and have not been reviewed for what they print or embed. They are held back until
that review. The mechanisms above are enough to write equivalents.
