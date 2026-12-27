# Boot, A/B slots and the fallback counter

## The boot chain

SBL, then the secure world (TZ), then UEFI with Qualcomm's ABL (an EDK2 `QcomModulePkg` build from Qualcomm's
LE "owrt" tree for the SDX75). ABL verifies and starts an Android boot image from `boot` (slot a) or `boot_b`
(slot b), and picks one of the device trees appended to it by msm-id and board-id.

The stock boot image:

- Android boot image header version 2, page size 4096.
- An uncompressed arm64 kernel `Image` (about 37.6 MB), load address 0x80008000, no RAM disk.
- Two device trees appended.
- Command line with `skip_initramfs`, `enforcing=0`, `console=null`, `loglevel=0`. The boot loader itself adds
  `ubi.mtd=55 root=ubi0:rootfs_a` or `rootfs_b` with `rootfstype=ubifs`.

The stock command line has no `androidboot.slot_suffix`. The `root=` argument the boot loader adds names the
running slot (`rootfs_a` or `rootfs_b`), and the slot tool says it too.

## The boot image signature

This is Qualcomm's "LE verified boot":

1. After the end of the image, at the next page boundary, sits a 256-byte RSA-2048 PKCS#1 v1.5 signature of the
   SHA-256 of everything from the header to the image end. It is padded to 2048 bytes.
2. A second signature of the same kind follows, over everything before it (image plus the first padded
   signature).

Both stock signatures verify against the single certificate inside ABL. That certificate is the sample "LE OEM"
certificate that Qualcomm ships in its public LE boot loader source. Inseego did not replace it. The matching
private key is the LE sample verified-boot key that Qualcomm's public LE build recipes sign with (file name
`vble-qti.key` in those trees; not the `qti.key` beside it, and not the Android `qcom.key`).

Proof on this unit: signing the unmodified stock boot image with that sample key gave signatures byte for byte
equal to the two stock ones. An image of our own, signed the same way, booted with no unlock and no boot loader
write.

The recipe, as in the public build recipe:

```
openssl dgst -sha256 -binary image > hash
openssl pkeyutl -sign -in hash -inkey <sample key> -pkeyopt digest:sha256 -pkeyopt rsa_padding_mode:pkcs1
# pad the 256-byte result to 2048 bytes, append; then repeat once over image + first padded signature
```

The key is not in this repository. Whether an OpenWrt build may ship or use a vendor's sample key is an open
question for the project (see `docs/upstream-plan.md`).

## What is known about the rest of the chain

- The boot loader stages carry Qualcomm's `sectools` default signing chain beside Qualcomm's own. That suggests
  the secure boot fuses are not programmed with an Inseego key. It is **not proven**: reading the fuse file
  restarted the unit, and nothing else was probed.
- ABL has fastboot with `flashing unlock`, a vendor password check, and `oem device-info`. Lock state lives in
  `devinfo` (all flags zero = locked). None of this was used.
- ABL says slot switching can also be driven by a GPIO. Not studied.
- ABL can pass a serial console (`console=ttyMSM0,115200,n8`); this unit boots with the console off. No UART
  pads were located.

## Slots

Every partition exists twice. `recoveryinfo` (mtd42) holds the slot record. Two parts:

- **The boot set**: which slot is the confirmed one, and which slots are marked unusable.
- **The trial boot**: "start slot X up to N times; if nobody confirms it, go back to the confirmed slot".
  N is 7 on this unit. If going back fails as well, the record can send the unit to emergency download mode.

The stock tool is Qualcomm's `abctl`:

| Command | What it does |
|---|---|
| `--boot_slot` | Prints the running slot (`_a` or `_b`) |
| `--print_rci` | Prints the record, read-only |
| `--set_active 0` or `1` | Arms a trial boot of that slot: trial on, failed count 0. The confirmed slot is left as it is |
| `--set_success` | Confirms the running slot and switches the trial off |
| `--set_unbootable` | Marks a slot unusable |

On stock, an init script at start position 97 runs `--set_success` once userspace is up.

`abctl` drops to user 1000 and group 6 when those exist on the system, and then cannot open the partition
unless its device node is owned by them. The wrapper `fx-abctl` in `src/files/` sets that first.

### What was proven on hardware

- Slot b was started 7 times without a confirm: the boot loader went back to slot a by itself.
- The boot loader adds one to the failed count at **every** start of the trial slot. Restarts in quick
  succession use the tries up. During a test run with many restarts the unit fell back to stock mid-test.
- The counter only protects against a system that never confirms. A stock userspace on a broken kernel still
  confirmed itself at position 97 and then restarted in a loop every 8 minutes without ever going back.

### How the port uses it

The port never confirms slot b. Every boot of OpenWrt is a trial boot, and slot a (stock) stays the confirmed
slot. That keeps the boot loader's own way back alive:

- `fx-deadman` (start position 00) waits 10 minutes. If the system is healthy (the LAN bridge has an address and
  the SSH service runs) it re-arms the trial for slot b, which sets the failed count back to 0. If not, it
  arms slot a and restarts.
- `/tmp/fx-keep` forces "healthy", `/tmp/fx-fail` forces the return.
- So: seven restarts in a row that each come before the ten-minute mark, or one boot that is not healthy at
  ten minutes, end on stock.

A second, independent latch guards the modem and radio bring-up: `/etc/init.d/fx-radio` counts each start in
`/etc/fx/radio-tries`, clears the count 90 seconds after a good bring-up, and skips the bring-up at 2. The unit
then still comes up with LAN and SSH. `/etc/init.d/fx-radio rearm` clears it.

### The record format, and a free tool

`native/openwrt/package/utils/qcom-abslot/` is our own slot tool (one C file, no dependencies). The record
layout and checksum are at the top of its source. In short: a 0x94-byte record in the first page of the
partition, two parts with magic words, each closed by a CRC-32 (polynomial 0x04c11db7, start value all ones,
most significant bit first, no final inversion) that is taken over a number of **bits**, not bytes.

Commands: `show`, `running`, `try a|b`, `confirm`, `bad a|b`; `-n` for a dry run, `-d FILE` to work on a copy.

State of proof:

- Replaying the vendor tool's past actions on a saved record gives the unit's current record byte for byte.
- `try b` was written to flash on the unit on 2026-12-25. The partition was byte-identical to what `abctl`
  writes, and the boot loader accepted it at the next two restarts.
- `confirm`, `bad` and `try a` have not been run on hardware.
- A write that is interrupted leaves the record empty (the same holds for the vendor tool). What the boot
  loader does with an empty record is not known. Write it at quiet moments with steady power.

## Kernel command line markers used by the port

The signed boot images carry extra words so that scripts can tell what they run on:

| Word | Meaning |
|---|---|
| `fxow=1` | Our system |
| `fxk=N` | Which of our kernel builds (1 to 5) |
| `fxwifi=open` | Use the open ath12k driver, not Qualcomm's Wi-Fi stack |
| `iommu.strict=0` | With our SMMU patch: lazy IOTLB flushing for PCI devices (see `docs/wifi.md`) |

## What must never be written

1. **Any boot loader partition** (`sbl`, `xbl`, `tz`, `abl`, `aop` and the rest of the chain). There is no
   public recovery for this unit. The one published SDX7x emergency-download loader found is signed under a
   different Qualcomm root than this unit's boot loader names, so it will be refused if the unit enforces
   secure boot, and whether it does is unknown. Nothing in this port writes these partitions.
2. **`efs2`, `devinfo`, `sec`** unless you are restoring your own backup of the same unit. They hold the modem's
   calibration and the unit's identity.
3. **`modem` / `modem_b`**. The port only ever mounts them read-only.
4. **Both slots at once.** Keep one slot known good at all times. Write boot partitions by label (`boot`,
   `boot_b`), read back and compare before restarting.
5. **The stock data volume (`usrfs`) read-write from OpenWrt.** The port seeds its own `/data` from a read-only
   mount once and never mounts stock's writable.

## Hangs and how to end them

| Situation | What happens | Way out |
|---|---|---|
| Kernel crash, stock defaults | Unit parks in Qualcomm crash-dump mode (USB id 05c6:900e), LAN down, forever | Pull power and battery. `fx-hw` switches download mode off at boot so a crash restarts by itself in about 40 s and leaves a log in `/sys/fs/pstore` |
| `reboot` with the open Wi-Fi driver loaded and its firmware crashed | Userspace dead, link up, never comes back | Battery out. Avoid: `fx-radio shutdown` unloads the driver first and forces `sysrq b` if it will not unload |
| Stock screen driver sent a bad refresh rectangle | Driver lock stays held; later opens of the frame buffer hang, and so does `reboot` | Battery out. See `docs/leds-screen.md` |
| A kernel that hangs without crashing | Nothing restarts it unless the hypervisor watchdog is armed | Battery out |

There is no power button, so "power cycle" always means adapter out and battery out.

## The stock slot can update itself

The stock firmware installs over-the-air updates unasked (the user guide says within 48 hours of download). An
update could close the way in described in `docs/install.md`. While the stock slot can reach the internet,
either keep its WAN unplugged or block Inseego's update host name in your DNS. Remember that the stock system
answers on 192.168.1.1 with a DHCP server on its LAN.

## Timings seen

- Stock restart: about 2.5 minutes.
- OpenWrt: SSH after about 30 seconds to a minute; Wi-Fi and modem up in under 3 minutes on the early images.
- In service as a gateway: internet over cellular 89 seconds after power-on.
