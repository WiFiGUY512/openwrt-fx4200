# First boot of the mainline kernel on the FX4200: what is ready, what it risks, how to run it

**State 2026-12-25: prepared on the PC only. Nothing here has been written to the router.**
Needs a person at the unit (a kernel that hangs can only be ended by pulling the battery and the power plug).

## What is ready
- The first-boot kernel: Linux 6.18.71 + `native/patches/` + the three upstream backports named in
  `native/README.md` + the board file in its first-boot form, packed and signed like every boot image we have
  run (`build/mkboot.py` + `build/signboot.py`): 38.7 MB (the partition takes 53 MB). To build it: `build/ml618.sh`
  once, the backports, `build/mlfirst.sh`, then the two pack commands in `docs/building.md` section 3.3.
  - **The backports are not optional.** Linux 6.18 has no driver for this unit's only watchdog. Without them
    `mlfirst.sh` stops (the kernel configuration would otherwise drop the option without a word), because a
    test kernel that hangs with no watchdog can only be ended by pulling the battery.
  - **The first-boot form of the board file** (`native/sdx75-inseego-fx4200-firstboot.dts`) is the board file
    with every part whose driver has never run left switched off: the two 2.5G Ethernet MACs with their PHYs
    and PCS, the IPA data path and the modem processor. `mlfirst.sh` builds from it. The image built on
    2026-12-25 came from the board file as it was before those parts were written; the first-boot form was
    added afterwards and compiles, and a kernel built from it has not been started either.
- Inside the kernel: a small RAM disk (`native/boot/init`, OpenWrt 24.10's BusyBox). It touches no flash. It
  writes a report (CPUs, memory, flash partitions seen, PCIe devices and their drivers, network ports,
  temperatures, USB, watchdog, drivers still waiting) to the crash-log memory, tries to bring up a USB network
  to the PC (192.168.143.1), waits `fxhold=` seconds (120) and restarts by itself.
- The crash-log memory is laid out exactly as the vendor kernel's (1 MB at 0xa0800000, three 16 KB areas, no
  ECC), so after the test the stock system, where the test ends, shows the report under `/sys/fs/pstore` (`console-ramoops-0`,
  `pmsg-ramoops-0`).

## Checked on the PC before any boot (each one a way a first boot dies)
- **Memory Linux must not use** (`wsl/resmem.py`, the unit's own tree against ours): this unit's modem region
  is 35 MB larger than the reference chip's (ends at 0x9f400000, not 0x9d100000) and the access-control
  table is 1 MB, not 512 KB. Both are now in the board file. Every other region of the vendor tree is covered.
- **Same devices at the same addresses** (`wsl/dtcmp.py`): every device with an interrupt in our tree sits at the
  same address with the same interrupt lines in the unit's tree (NAND, USB, CPU frequency, serial, clocks, pins).
- **Power rails**: the unit's limits equal the reference board's for every rail (`wsl/genboard.py`).
- **Flash**: `efs2` (modem settings) is at 0xa80000 on this unit, not where the reference board has it; marked.
- **Boot image**: packed by the same code path as every image the unit has accepted.

## Kernel arguments the first-boot image carries, and why
`ignore_loglevel` (the stock arguments say `loglevel=0`, which would keep the report out of the crash-log
memory), `panic=5` (a panic restarts instead of hanging), `cpuidle.off=1` (no deep idle on the first try; the
vendor's own arguments switch sleep off on this unit too), `clk_ignore_unused pd_ignore_unused` (leave on
whatever the boot loader left on), `fxhold=120` (seconds the RAM disk waits before it restarts).

## How to run it
**In our own kernel partition (`boot_b`), stock as the way back.** It is the only way that agrees with the slot
rules (`docs/boot-and-slots.md`): slot a (stock) is the confirmed slot and stays whole, slot b is the trial.

1. Take the SIM out, or make sure the stock system cannot reach the internet when it starts (no cable towards
   a router): the test ends on stock.
2. Check that root on stock still works (the SSH service of `docs/install.md` step 3). It is the way back.
3. From our running system: keep a copy of the kernel image that is in `boot_b` now, write the test image to
   `boot_b`, read it back and compare, then restart. The trial of slot b is armed as at every start of our
   system.
4. The boot loader starts slot b up to 7 times. The test kernel never confirms, so after the 7th try the loader
   goes back to slot a, the stock system. That return was seen on this unit (seven starts of slot b without a
   confirm, `docs/boot-and-slots.md`).
5. On stock, read the report: the crash-log memory shows the last test start under `/sys/fs/pstore`.
6. Still on stock: write the kept kernel image back to `boot_b`, read back and compare, arm slot b
   (`abctl --set_active 1`), restart. Our system is back.

About 7 x (start + 2 minutes), 20 to 25 minutes, if the kernel restarts by itself each time.

**Do not put the test kernel into the stock slot's `boot` instead.** An earlier version of this note proposed
that (test in slot a, our system as the fallback) and called it the better way. It is wrong. Slot a is the
confirmed slot; the loader's way back from a failed trial leads to the confirmed slot; and a confirmed slot
whose kernel cannot start leaves the loader nothing to return to. What it does then is not known on this
unit, and one end the slot record allows is emergency download mode, for which there is no public recovery.

## What may happen
| Outcome | What is seen | Then |
|---|---|---|
| Works | lights dark or frozen (no light driver), restart every ~2.5 min, 7 times, then the stock system | read the report there, then step 6 |
| Kernel starts, restart fails | no restart after 3 min | pull battery and plug; counts as one try |
| Kernel hangs early | same | same; the report may be empty: then the only facts are "how far" guesses |
| Loader refuses the image | immediate return to the other slot | compare with a vendor image: device-tree match values |

Seven hangs mean seven battery pulls: each start of slot b uses one try, and only after the seventh does the
loader start stock. There is no shortcut from outside.

## Known unknowns that this boot answers
1. Does the loader accept a mainline device tree (it matches on `qcom,msm-id` / `qcom,board-id`; ours carries
   the unit's own values)?
2. The watchdog. This unit's only watchdog is the hypervisor's (Gunyah; the unit's own kernel uses it). The
   test kernel has mainline's driver for it (backported from 7.4) and the RAM disk arms it before the hold:
   from then on a hang or a failed restart ends in a restart by itself within 32 s. Not known: whether the
   hypervisor answers mainline's way of finding it, and whether anything guards the seconds before the RAM
   disk runs (if not, a hang that early still needs the battery pulled).
3. PCIe: do the three links train with our PHY tables, and do interrupts arrive (the vendor kernel uses a fixed
   message address, mainline goes through the IOMMU)?
4. NAND: are the partitions found (the SMEM partition table) and is `efs2` left alone (marked as secured in the
   board file at this unit's offset, 0xa80000)?
5. USB without the repeater chip the reference board has.

## Not in this kernel
The two 2.5G Ethernet MACs, the cellular data path (IPA), the lights, the screen, the battery chip, the buttons.
Wi-Fi's driver is built in but has no firmware in the RAM disk: the test only shows whether the chip appears.

## Second step, after the first-boot kit has answered: the OpenWrt-built RAM-disk image
The draft OpenWrt target's RAM-disk image (`native/openwrt/README.md`; about 47 MB when built on 2026-12-25 and
signed like the others; it fits the 53.5 MB boot partition). It is a whole
OpenWrt main system in RAM: procd, dropbear, ath12k + firmware package, r8169 for the PCIe LAN chips. It
writes nothing to flash. Only after the first-boot kit has shown that the kernel starts, the watchdog is
handled and PCIe finds the LAN chips, because this image has no report-and-restart script of its own.
**Before starting it:** plain OpenWrt comes up as 192.168.1.1 with a DHCP server on its LAN, which may be your own
router's address. Only the cable to the PC's own adapter may be in; no cable towards the house network.

## Third step, only after the second: the two 2.5G Ethernet MACs
Drafted 2026-12-25 (the patches that add the SGMII PHY, the secure-firmware call, the MAC glue, the PCS and
the Ethernet nodes; `native/patches/SERIES.md` lists them), never run. The images that were built for steps one
and two on 2026-12-25 came before these drivers and device-tree nodes existed. From this repository:

- step one builds from the first-boot form of the board file, which leaves both MACs off;
- step two, built from the draft target as it is now, takes the full board file with both MACs on and the
  MAC driver built in. To keep step two free of them, give the target the first-boot form of the board file
  (or set the same nodes to `disabled`) for that build;
- step three is the full board file.

What the third image adds, and what can go wrong that the first two cannot:
- the MAC driver asks the secure firmware to set up the interface block (one call, as the vendor driver
  does at start). If the firmware refuses, the MAC fails to start and says so; the PCIe ports are unaffected.
- register reads of the MAC and its PCS with the wrapper's clocks on. A read with a clock off would stop the
  kernel (the watchdog then restarts the unit, which uses up one of the 7 tries; after 7 the loader goes back
  to stock); the driver switches every clock on first.
- the PHY's four clocks into the clock controller, and the clock controller's choice of them as sources.

What to look at, over a PCIe port (eth of the r8169 driver): `dmesg | grep -i -e ethqos -e xpcs -e stmmac
-e qca808`, `ip link`, then a cable in the 2.5G port and `ethtool` for 2500 Mb/s.

## Fourth step, only after the third: the modem and the cellular data path, by hand
Drafted 2026-12-25 evening (`native/GAPS.md`, cellular section), never run. No image starts these on its own.
From a running native OpenWrt, over SSH, one line at a time, reading `logread` and `dmesg` after each:
1. `modprobe ipa` : the IPA draft touches its hardware for the first time (registers, GSI rings, memory
   regions). A wrong register here can stop the kernel; the unit then restarts and nothing is lost.
2. install the package files `libqrtr`, `tqftpserv`, `qcom-modem-boot` (and `qrtr-utils` to look around),
   `/etc/init.d/tqftpserv start`, then `/etc/init.d/qcom-modem-boot start` : mounts the unit's
   own modem firmware read-only and starts the modem processor. The mount is read-only, but attaching UBI to
   the modem's partition may do housekeeping writes of its own there (and on a NAND driver that has not run
   before): this step is not "no writes to flash", and it comes only after the earlier steps are proven.
3. `qrtr-lookup` (the modem's services appear), `logread -e tqftpserv` (the files the modem asks for),
   `cat /sys/class/remoteproc/remoteproc*/state`, `ls /sys/class/net` (an `rmnet_ipa0` device is the sign
   that the modem and IPA found each other).
Do not enable the script at start (`enable`) before all three have gone well twice.

