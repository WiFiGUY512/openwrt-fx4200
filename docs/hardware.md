# Hardware

What was identified on one Inseego Wavemaker FX4200 (hardware model FX4210, revision 1, sold for AT&T and
unlocked). Read from the running unit, its device tree and its stock firmware between 2026-12-23 and 2026-12-26.
Items marked "datasheet" were not verified on the unit.

FCC ids: PKRISGFX4210 (router), PKRISGRM4210 (module). Both filings list internal photos.

Stock firmware on the unit when it arrived: HLA 2.27.1, OS 5.15.1.2, application 1.083.1.6, PRI 4.247.1.
Modem firmware build dated 2025-10-31, build name "pinnacle".

## SoC

- Qualcomm SDX72 (Snapdragon X72). The kernel reports "SDXPINN"; the SoC id string is `SDX_PINNACLES_L`.
- Device tree the boot loader picks: "SDXPINN IDP CPE V2 MOONRISE", compatible `qcom,sdxpinn-idp`,
  board-id `0x3020022 0x403`, msm-id `0x244 / 0x262 / 0x22c / 0x261`.
- 4 x Cortex-A55. The stock kernel pins the cpufreq governor at "performance", 2.2 GHz. "schedutil" is
  available; a test showed no difference in temperature or speed (47 C either way).
- Linux runs under Qualcomm's Gunyah hypervisor (8 MB reserved at 0x80000000; the hypervisor adds a
  `/hypervisor` node to the device tree at boot). The only usable watchdog is the hypervisor's. The chip's own
  timer at 0x17410000 is switched off in the vendor tree.
- SDX72 has no name in mainline Linux. Its sibling SDX75 does (`sdx75.dtsi`), and Qualcomm's own tree treats
  the two as one chip.
- PMICs: PMK8550 and PMX75 answer. PM7550BA (bus address 7) and PMG1110 (0xa) are in the vendor tree but do not
  answer on this unit, so the eUSB2 repeater the reference board has is absent. USB works anyway.

Do not read `/sys/bus/nvmem/devices/qfprom56/nvmem` on the stock kernel: it restarted the router at once.

## Memory

1.5 GB RAM. About 1.45 GB is free under a plain OpenWrt userland.

Reserved memory differs from the SDX75 reference board in two places: the modem region is larger
(0x8e000000, length 0x11400000, against 0xf100000 in mainline's `sdx75.dtsi`) and the access-control table is
1 MB at 0x81380000 (512 KB in mainline). A crash-log region (ramoops) sits at 0xa0800000, 1 MB, three 16 KB
areas, no ECC.

## Flash

Raw NAND, no SD or eMMC. 4096-byte pages with 224 bytes of spare area, 256 KB erase blocks. 56 MTD partitions,
all in A/B pairs. On the unit as shipped both members of every pair were identical except `sbl`.

Partitions known by name and number (the full list of 56 is in the unit's own partition table; only the ones
the port touches or must avoid are listed here):

| Partition | MTD number | What it holds |
|---|---|---|
| `sbl`, `xbl`, `tz`, `abl`, `aop` and the rest of the boot chain | low numbers | Boot loaders and secure world. Never written by this port |
| `efs2` | 3 | The modem's settings store: NV items, band and carrier settings, RF calibration. At 0xa80000, length 0xb00000 |
| `boot` | 35 | Slot a kernel: Android boot image, about 53.5 MB of room |
| `boot_b` | 36 | Slot b kernel |
| `modem` | 38 | Slot a modem firmware (a UBI device of its own, volume 0 is a UBIFS) |
| `modem_b` | 39 | Slot b modem firmware |
| `devinfo` | 41 | Device information, including the boot loader's lock flags |
| `recoveryinfo` | 42 | The A/B slot record and the trial boot counter |
| `sec` | 44 | Security data |
| `misc` | not noted | Holds "boot" / "boot_b" names in UTF-16 |
| `emac` | not noted | Seen in the backup list; contents not studied |
| `system` | 55 | The big UBI device: volumes `rootfs_a`, `rootfs_b`, `usrfs`, `cachefs`, `systemrw`, `persist` |

The `system` UBI device has no free blocks: every volume keeps the room it was made with. UBIFS geometry used
for a root volume image: minimum I/O 4096, logical erase block 253952, at most 1446 blocks, LZO.

There are no `modemst` partitions. On NAND the modem owns its settings store (`efs2`) directly, so Qualcomm's
`rmt_storage` service exits by itself here, on stock as well, and an open `rmtfs` is not needed.

No bad blocks were reported on this unit.

## Ethernet

Four jacks. The owner's labels for them: WAN/LAN1, LAN2, LAN3, LAN4.

| Linux name (vendor kernel) | Hardware | Notes |
|---|---|---|
| `eth1` | SoC MAC 1 + QCA8081 PHY at MDIO address 0x18 | The 2.5G jack marked WAN/LAN1. PHY reset pin 108, interrupt pin 109 |
| `eth0` | SoC MAC 0 + QCA8081 PHY at MDIO address 0x1c | The second 2.5G port. PHY reset pin 96, interrupt pin 97 |
| `eth2`, `eth3` | Realtek RTL8168H (PCI 10ec:8168) on PCIe ports 1 and 2 | 1G. Vendor out-of-tree `r8168` driver on stock; mainline's `r8169` covers the chip |

The two SoC MACs:

- Synopsys XGMAC2 core (Synopsys id 0x31, user id 0x76) inside a Qualcomm wrapper, version 4.0.0. Registers at
  0x23040000 (MAC 0) and 0x22fc0000 (MAC 1).
- A Synopsys XPCS, memory mapped in a Qualcomm layout of its own (one register per 32-bit word).
- Qualcomm's serial PHY at 0xffa000. The link runs SGMII up to 1G and 2500BASE-X at 2.5G; the QCA8081 changes
  between the two by speed.
- The wrapper's interface block (0x230bf000 on MAC 0) is closed to Linux. The vendor driver sets it through a
  secure-world call (SCM service 6, command 0x0d). Never read that block with a memory tool on the unit.
- The PHY id is 0x004dd101. A second MDIO answer per bus at address + 1 is not a second port.
- The PHY core supplies are 0.7 V and 1.05 V in the vendor tree although both PHYs are the same part. Not measured.

MAC addresses: the real ones live in modem NV items that Inseego's own program reads at boot. Without that
program the 2.5G ports come up with a fixed default address from the vendor Ethernet driver. Reading the real
addresses on OpenWrt is not done yet.

Measured on the vendor kernel: iperf3 from the router through `eth1` reached 2.35 Gbit/s in both directions,
with one stream as well. The 1G ports have scatter-gather and TSO off (the same default as OpenWrt's `r8169`).

Raising the MTU of `eth1` (to 2000) and then restarting Wi-Fi crashed the kernel twice on one kernel build and
restarted the unit on a later one (SMMU "TLB sync timed out"). Leave the port MTU at 1500.

## PCIe

Three root ports.

| Port | Device | Reset pin (PERST) | Wake pin |
|---|---|---|---|
| pcie0 | Wi-Fi, QCN9274, two lanes, Gen4 PHY | 44 | 42 |
| pcie1 | RTL8168H LAN chip (two lanes wired, the chip uses one), Gen3 PHY | 125 | 123 |
| pcie2 | RTL8168H LAN chip, Gen3 one-lane PHY | 122 | 120 |

The vendor kernel gives the PCIe controllers the fixed address 0xa0000000 for message interrupts.

## Wi-Fi

- Qualcomm QCN9274 hw2.0, PCI id 17cb:1109, at 0000:01:00.0. The stock firmware calls it QCN9224.
- One chip, two radios ("dual-mac"): 2.4 GHz and 5 GHz, 2x2 each, Wi-Fi 7 (EHT) capable. No 6 GHz radio.
- The chip's own board id (OTP) is blank. The stock software overrides it to 0x1003 and uses a board file named
  for that id. Bit 0x1000 of the board id is how mainline ath12k knows to load the dual-mac firmware image.
- No ART partition and no calibration files: the stock system runs a cold boot calibration at every start and
  saves the result (about 2.6 MB) in its data volume.
- 3.3 V supply to the module is switched by a pin.
- The radios come up with a different placeholder MAC address at every driver load. The real ones are in the
  modem's NV store, as for Ethernet.

More in `docs/wifi.md`.

## Modem

- Part of the SDX72 itself, not a separate module. It reports model FX4210, firmware 2.27.1.
- Started by Linux through remoteproc; its firmware is a UBIFS volume in the `modem` / `modem_b` partition.
- Two physical SIM slots. Neither card slot reports an eUICC and no third embedded slot was seen.
- One modem, two IMEIs. The firmware is a multi-SIM build, with dual standby switched off in its settings.
- Packet engine: Qualcomm IPA version 6.0 (hardware version code 25).
- Control paths from Linux: QRTR (the modem is node 3) for QMI, and AT command channels `/dev/at_mdm0`,
  `/dev/smd7`, `/dev/smd8`.
- GNSS receiver inside the modem, reached through the QMI location service.
- Inseego lists the FX4200 as certified on T-Mobile, Verizon and AT&T. A band scan on the bench heard LTE and
  5G from several US carriers.

More in `docs/cellular.md` and `docs/gps-and-time.md`.

## Antennas

Internal antennas for cellular, Wi-Fi and GNSS. The model also has external cellular antenna ports, chosen by
a **physical slide switch** on the case marked for external antennas ON/OFF (the stock help text describes
it). The stock device tree has no antenna switch lines, and the software setting for it is hidden in the stock
UI, so software cannot move it as far as is known. On the test unit the switch was ON.

The GNSS antenna is inside the case. Indoors it hears satellites; a first position took about ten minutes of
listening from cold, and three-minute sessions gave none (`docs/gps-and-time.md`).

## Front screen

- 256 x 32 pixel OLED, 16 grey levels, 4 bits per pixel, 128 bytes per row, 4096 bytes per frame. The left
  pixel of each pair is in the low nibble.
- The controller is an SSD1362-class OLED driver. The stock kernel driver and device tree call it
  `nvtl,st7789v2` / `nvtl_st7789v2`, but it is not an ST7789 and the driver's "16-bit colour" report is wrong
  for this glass.
- SPI bus 0, chip select 0, mode 0, 5 MHz.
- Pins: logic supply 77 (high = on), reset 99 (low 10 ms, then high), panel drive supply 74 (high), data/command
  98.
- The stock device tree's `mifi_led` node (a "gpio-leds" green LED on pin 74) is really the panel's drive
  supply. On a kernel without Inseego's screen driver the LED driver grabs that pin and blocks the screen until
  it is unbound.

More in `docs/leds-screen.md`.

## Lights and the board microcontroller

Three front lights: signal, Wi-Fi, and an internet light. They are not GPIO LEDs. A board microcontroller
(firmware 0.0.032 on this unit) drives them and is spoken to with plain AT commands over a UART:

- `/dev/ttyHS0`, 115200 8N1 (UART at 0x98c000, Qualcomm's GENI serial driver).
- Its reset-hold line is pin 23 of the SoC's pin controller. It must be driven high. On the stock kernel
  Inseego's driver does that; on another kernel something else has to.
- Without Inseego's driver the tty starts at 9600 baud: set 115200 first.

The same microcontroller reports the battery and charger. It also has reset, power-off and firmware-upgrade
commands. Do not send those.

## Battery

- 5050 mAh (datasheet).
- No `power_supply` class device in the kernel. State comes from the microcontroller, read-only:
  `AT+BATEXIST?`, `AT+BATCAP?`, `AT+BATFULL?`, `AT+BATTEMP?`, `AT+BATTERR?`, `AT+BATTINFO?`, `AT+CHGEXIST?`,
  `AT+CHGSTATE?`, `AT+PDSTATE?`.
- Seen: 100 %, battery present, USB power delivery contract 9 V 3 A.
- There is no current sensor reading, so run time can only be found by a timed run on the battery. Not done.
- With the power adapter plugged in, `poweroff` restarts the unit instead of switching it off.
- From Inseego's guide, not checked here: on battery at 40 % or less the stock firmware switches LAN jacks 3
  and 4 off, and at 5 % it shuts down cleanly. Its battery page shows a discharge current, so a reading
  exists somewhere that this port has not found.

## USB

- One USB-C data port: DWC3 at 0xa600000, fixed in device (peripheral) mode in the stock device tree.
- A separate USB-C port for power.
- A USB-C controller chip, AW35616 (I2C address 0x60, interrupt pin 84, switch pin 79). Its driver is not in
  public source. It is only needed for host mode and plug orientation; device mode works without it.
- Stock USB identity: 1410:B020, a composite of RNDIS, a vendor HID interface and an empty mass storage device.
  No ADB, serial or DIAG interface on stock.
- Under OpenWrt a configfs gadget works with the public drivers: NCM + ACM, or a DIAG function.

## Buttons

- A DISPLAY button, seen by Linux as input device "soc:lcd_keys" (`/dev/input/event3` on the vendor kernel).
- **No power button.** With the battery in, pulling the power adapter does not switch the unit off. To force it
  off or to end a hang: unplug the adapter and take the battery out for a moment.
  Inseego's guide calls the DISPLAY button the on/off button: on stock it switches the unit on, and "off" is an
  entry in the display's menu that is held for three seconds. Neither is wired up under this port.
- A reset button behind the front cover, beside the SIM slots. On stock: one second restarts, five seconds
  resets to factory settings. Under this port it is not tested; OpenWrt's usual button scripts are in the
  image.

## Sensors and thermal zones

- More than 30 thermal zones are readable on the vendor kernel. The SoC's sensor block has 12 sensors, named in
  the vendor tree: `aoss`, `cpuss0` to `cpuss3`, `ethphy`, `mvmss`, `mdmq6`, `ctile`, `mdmss0` to `mdmss2`.
  Trip points there are 125 C and 135 C.
- The modem's radio parts have zones of their own on the vendor kernel (names starting `sdr0`, and `sdr0_pa`
  for the power amplifier). The Cellular page shows the hottest of each group.
- Idle temperature seen: about 47 C.
- SX932X proximity sensors (for transmit power back-off near people): present in the stock kernel
  configuration as an Inseego option, driver not in public source, not used by the port.
- An ADC ("vadc"), an RTC and the hypervisor watchdog are present.

## Pin summary

SoC pin controller ("tlmm") pins that were identified:

| Pin | Use |
|---|---|
| 23 | Light microcontroller reset-hold (drive high) |
| 42, 44 | PCIe 0 (Wi-Fi) wake, reset |
| 74 | OLED drive supply (wrongly described as a green LED in the stock tree) |
| 77 | OLED logic supply |
| 79, 84 | AW35616 USB-C chip: switch, interrupt |
| 86, 88 | Ethernet PHY core supplies (as the vendor tree has it; not confirmed on the board) |
| 96, 97 | QCA8081 on MAC 0: reset, interrupt |
| 98, 99 | OLED data/command, reset |
| 108, 109 | QCA8081 on MAC 1: reset, interrupt |
| 110, 111 | Reserved (not to be touched by Linux) |
| 120, 122 | PCIe 2 (LAN) wake, reset |
| 123, 125 | PCIe 1 (LAN) wake, reset |

On the vendor kernel the sysfs GPIO number is the pin controller's base plus the pin (the base was 379 on this
unit, so pin 23 was GPIO 402). Find the base by the chip label `f000000.pinctrl` instead of assuming it.

## Stock kernel facts

- Linux 5.15.153, built with Android clang 14, thin LTO, from Qualcomm's `sdxpinn-cpe-wkk` configuration plus
  Inseego's own options.
- Module signatures are forced and the signing key is made at build time, so no own modules on the stock
  kernel. No kexec, no `/dev/mem`. Console is off (`console=null`).
- 47 stock kernel modules. All of their symbol versions match a build of Qualcomm's public `msm-5.15` source at
  the same version, which is what makes an own kernel with the stock modules possible.
- Inseego's own kernel parts are not in public source: the screen driver, the `/sys/mifi` helpers, the SX932X
  sensors, the AW35616 USB-C driver.
- A kernel thread of Qualcomm's (`smcinvoke_adci_thread`) sits in uninterruptible sleep, so the load average
  rests at about 1.0 with nothing running.
