# Wi-Fi

The radio is a Qualcomm QCN9274 hw2.0 on PCIe (PCI id 17cb:1109): one chip, two radios, 2.4 GHz and 5 GHz, 2x2,
Wi-Fi 7 capable. No 6 GHz.

Two ways to run it were proven. The first uses Qualcomm's closed Wi-Fi stack from the stock firmware. The
second uses the open `ath12k` driver and has been the default since 2026-12-24.

Test client for every figure below: an Intel BE200 laptop card close to the router, RSSI near -36 dBm.

## The open ath12k path (current)

### What it took

| Piece | Finding |
|---|---|
| Kernel | The vendor 5.15 kernel has cfg80211 and mac80211 built in. They must become modules so a newer stack can load. Setting them to `m` changes no symbol versions, so the stock modem and IPA modules still load. Switching them **off** changed 3005 symbol versions and would have broken those modules |
| Driver | backports 6.16 builds on this 5.15 kernel with about 20 small compile shims. backports 6.6.15 also builds but is a dead end: its init for a dual-mac chip makes the firmware crash the moment the WMI init command is sent, with three different firmware versions |
| Firmware | linux-firmware `ath12k/QCN9274/hw2.0`, WBE.1.6. This kernel's MHI layer loads by file name, so the split `amss.bin` and `amss_dualmac.bin` must sit beside `firmware-2.bin` |
| Dual-mac selection | Mainline 6.16 and later load the dual-mac image when the chip's board id has bit 0x1000. This unit's OTP board id is blank, so a module parameter was added: `insmod ath12k.ko board_id=0x1003` |
| Board file | The unit's own board file, taken from the stock firmware, as `board.bin`, with `regdb.bin`. Not redistributable; not in this repository |
| `michael_mic.ko` | Must be loaded. Without it every station add fails with "failed to setup rx defrag context" |
| Direct-buffer users | The firmware names module ids the driver does not know. They are skipped instead of failing |

Result: one wiphy (`phy0`) holding both radios, 41 channels, 2x2, EHT capabilities.

### hostapd

Three were tried:

1. Qualcomm's own hostapd from the stock firmware: on mainline nl80211 the AP transmitted at 20 MHz only.
2. OpenWrt 23.05's `wpad-mbedtls`: works, has WPA3 and 802.11ax, no 802.11be.
3. OpenWrt 24.10's `wpad-mbedtls` (hostapd 2.12-devel): has 802.11be. It runs on the 23.05 userland from a
   private directory with its own libraries. This is what runs now. It also registers `hostapd.<ifname>` on
   ubus (client lists, BSS transition requests, radio measurement, channel switch).

Never run `hostapd -t <conf>` to "test" a configuration with these builds. `-t` means timestamps: it starts a
second hostapd on the live interface and takes the network down.

### Integration with OpenWrt

`fx-wifi-open` (in `src/files/usr/sbin/`) reads the normal `/etc/config/wireless`, writes one hostapd
configuration per radio, and is driven by netifd through a small wireless handler
(`lib/netifd/wireless/fxopen.sh`, and a `mac80211.sh` variant). Points worth knowing:

- It takes OpenWrt's own option names. Which ones, and what happens to the rest, is the next section.
- A network's place (a bridge, a VLAN of a bridge, routed, a tunnel) follows its `network` option as on any
  OpenWrt device: the handler asks netifd and passes the answer on. See `networks.md`. In `src/files/`
  since 2026-12-27 and proven in a virtual router; the unit in service still has the rule from before
  (`lan` is `br-lan`, any other name N is `br-N`).
- `wifi down`, `wifi up`, `wifi reload` and LuCI's Scan work. A killed hostapd is restarted by netifd.
- netifd's default "reconfigure without teardown" clashed with the handler ("setup failed, retry=3" on every
  change). The radio sections carry `option reconf '0'`.
- LuCI and iwinfo only find a radio whose section name starts with `radio`, and iwinfo 23.05 needs the
  `path` option without a leading `platform/`.
- The image needs `wireless-regdb`, and the country must be set (`iw reg set`), or everything reports
  country "00".
- HT and VHT capability flags must be written into the hostapd configuration. The first version left them out;
  the AP then advertised a maximum aggregate of 8 kB and 5 GHz upload sat at about 100 Mbit/s. The script now
  derives the flags from `iw phy` by table.
- MAC addresses: the chip gives a new placeholder at every load. The script derives stable locally
  administered addresses from the LAN bridge's address until the real ones can be read from the modem's store.
- Before any restart the driver is unloaded first (`/etc/init.d/fx-radio shutdown`), with a forced restart if
  it will not unload within 15 seconds.

### The settings it understands, and what it does with the rest

State, 2026-12-26: this section describes the script as it is in `src/files/`. It was written and tested
off the unit that evening (see "Trying settings without a radio" below) and put on the unit the same night,
with `multicast_to_unicast` switched on for the three tunnel networks. On the unit: `check` said nothing
about the settings in service; the hostapd files the new script wrote from them were identical to the ones
running; with the option, three lines more. Each radio was restarted once through netifd and was back
within five seconds, the bridge port switch read 1 on the three networks (0 before), a ping to the internet
lost nothing, and the first client was back 74 seconds after its radio went down. Of the options added that
day, only `multicast_to_unicast` has been on a radio: fast roaming, the address list, `rnr`, `beacon_int`
and `noscan` have not. Whether small devices now keep their DHCP offers on these networks is still to be
seen over days.

How it was put on a unit in service, for anyone doing the like: copies of the script, the handler and the
settings on the unit; a timer that puts them back and restarts the radios unless a mark file appears;
`check`; the comparison of hostapd files above; then each radio alone (`ubus call network.wireless down`
and `up` with its `device`), with a look at hostapd's state after each. netifd keeps the handler's option
list from its own start, so it will not notice a change of a newly declared option until it starts again:
restart the radio by hand until then.

The script is not OpenWrt's `mac80211.sh`. It reads a fixed set of options, and the rule is: **a setting is
carried out as written, or it is named. Nothing is guessed.**

| Section | Options read |
|---|---|
| Radio (`wifi-device`) | `band`, `hwmode`, `channel` (a number), `htmode` (its width: 20, 40, 80, 160), `country`, `disabled`, `txpower`, `he_bss_color`, `beacon_int`, `noscan`, `hostapd_options`; this port's own `be` (0 = no Wi-Fi 7 rates), `caps`, `caps_skip`; and `type`, `path`, `reconf`, which belong to netifd and LuCI |
| Network (`wifi-iface`) | `device`, `mode` (`ap` only), `ssid`, `network`, `ifname`, `disabled`, `hidden`, `isolate`, `encryption` (`none`, `psk`, `psk-mixed`, `psk2`, `sae`, `sae-mixed`), `key`, `sae`, `sae_password`, `sae_pwe`, `ieee80211w` |
| Network, roaming and steering | `ieee80211k`, `rrm_neighbor_report`, `rrm_beacon_report`, `bss_transition` (`ieee80211v`), `rnr`, `ieee80211r` with `nasid`, `mobility_domain`, `ft_over_ds`, `ft_psk_generate_local`, `reassociation_deadline`, `r0kh`, `r1kh`, `r1_key_holder`, `r0_key_lifetime`, `pmk_r1_push` |
| Network, the rest | `maxassoc`, `dtim_period`, `max_inactivity`, `disassoc_low_ack`, `skip_inactivity_poll`, `wnm_sleep_mode`, `proxy_arp`, `uapsd`, `time_advertisement`, `time_zone`, `multicast_to_unicast`, `multicast_to_unicast_all`, `macfilter` with `maclist`, `hostapd_bss_options` |

Most network options are rows of a table in the script (option, hostapd line, kind), so a new plain option is
one row. Every option must also be declared in the netifd handler (`fxopen.sh`), or netifd does not restart
the radio when it changes.

`fx-wifi-open check` reads the settings, changes nothing, and prints one line for each thing it would not
carry out as written:

```
refused: guest: encryption 'owe': this script makes none, psk, psk-mixed, psk2, sae, sae-mixed only
ignored: radio1.cell_density: not an option this script knows
```

It ends with 0 when it has nothing to say, 1 when something is ignored, 2 when something is refused. With
`FX_CONF=FOLDER` it reads `FOLDER/wireless` instead of the system's file, so a copy can be checked before it
is put in place. At a start the same lines go to the system log once per radio.

- **Refused** means that network is left out and the others on the radio start. A network is refused for an
  encryption kind the script cannot make (enterprise, OWE and so on), a mode other than `ap`, a password
  that is not 8 to 63 characters (WPA3-only: no password at all), or a radio that is not in the settings.
  Before this check an unknown encryption kind fell through to the WPA2 branch: an enterprise network would
  have come up as a WPA2 network with whatever stood in `key`.
- **Ignored** means the rest is carried out. Unknown options are ignored and named, because LuCI itself
  writes options this script has no use for (`cell_density`), and a radio that stays down over one of them
  would be worse.

What differs from OpenWrt's own script, on purpose or by limit:

- **No automatic channel.** This build cannot pick a channel. `channel auto` becomes 149 on 5 GHz and 6 on
  2.4 GHz, and `check` says so. `channels` and `acs_exclude_dfs` are accepted and have nothing to act on.
- **The mode part of `htmode` is not read.** 802.11n and 802.11ax are always on, 802.11be unless `be` is 0.
- **CCMP is the one cipher.** A cipher after a `+` is not set; `check` names any but `ccmp` and `aes`.
- **Fast roaming** writes the lines OpenWrt's script writes, with its defaults (the roaming domain from the
  network name, a name of its own from the address, local key making on), in its order, so that a router and
  OpenWrt access points with the same name and password should hand clients over. The roaming domain was
  compared with a household access point on OpenWrt's development tree: the same value. The reassociation
  deadline defaults to 20000, as on OpenWrt's present scripts (the older shell script: 1000). `ft_iface` is not written:
  it is OpenWrt's addition to hostapd, and without it hostapd uses the bridge, which is the same here. Not
  tried between two devices.
- **`multicast_to_unicast`** does two things, as an access point on OpenWrt's present scripts was found to
  have both: hostapd's own setting, which sends frames for a group or for everyone to each client on its
  own, and a switch of the interface's bridge port, written after the interface joined its bridge. netifd
  sets that switch on bridges it made; this port's tunnel bridges are not netifd's. On the household's
  access points it was this pair that stopped small devices on 2.4 GHz from missing DHCP offers.
  `multicast_to_unicast_all` is hostapd's setting alone.
- **Lines given by hand** (`hostapd_bss_options`, `hostapd_options`) are written last, in the order given, so
  they win. A list value with a space in it comes out of `uci` in quotes: the script takes them off. Before
  2026-12-26 such a line was written with the quotes, which hostapd does not accept.

#### Trying settings without a radio

`src/tools/wifilab/run.sh` runs the script's settings side with no Wi-Fi hardware. In the LuCI lab's virtual
router (real OpenWrt, real `uci`) it runs `check` and `conf` on made-up settings files, with `FX_CONF` and
`FX_RUN` pointing at folders of their own. Then the hostapd files are read by the hostapd build the unit
runs (OpenWrt 24.10's, under `qemu-user`): a line or value that build does not accept shows as an error,
and hostapd then stops for lack of a radio, as expected. A file with one wrong line added proves the reader
does object.

The cases (`cases.sh`), 92 checks, all passing on 2026-12-27:

- settings shaped like the unit's own: nothing to say, and the files are byte for byte what the script
  before the change wrote;
- two networks as a household's OpenWrt access points have them (WPA2+WPA3 with fast roaming and key holders
  from a file, and a WPA2 network for small devices), fixed channels;
- an enterprise network, OWE, client mode, a short password, a network on a radio that does not exist,
  unknown options, `channel auto`, a 320 MHz width, a TKIP cipher: each named, none in the files;
- an address list both ways, key holders made from the password, several WPA3 passwords, `sae_pwe`;
- a network name longer than 32 bytes or missing: refused (hostapd would not start the radio);
- twelve Wi-Fi networks on twelve kinds of network (a bridge, a VLAN of a bridge, a bridge with a tagged
  port, routed, the bridge form of before 21.02, two VXLAN tunnels' bridges, a plain port, none named, one
  that is not there, two named, a bridge that exists but is not in the settings): the `bridge=` line each
  gets, or none, and what `check` says.

`src/tools/netlab/run.sh` is the other half: real netifd with this port's handler and stand-in interfaces,
to see where netifd itself puts each kind. See `networks.md`.

What this does not show: anything on air. Whether a client roams, whether the bridge port switch has its
effect on the tunnel bridges, and whether the driver takes `rnr` are for a radio to say.

### Our patches on this path

In `src/patches-vendor-kernel/`:

| Patch | What |
|---|---|
| 0001, 0002 (SMMU) | Qualcomm's SMMU code pins "atomic" device groups to strict mode: a full IOTLB flush on every unmap. ath12k unmaps every packet, so one core was pegged and throughput was about 130 Mbit/s both ways. 0001 let every atomic group follow `iommu.strict`; that put the NAND controller in lazy mode too and crashed the kernel some hours later ("Unhandled arm-smmu context fault from 1c98000.nand"). 0002 limits it to PCI devices. Use 0002 |
| 0003 (ath12k scan) | A scan of all channels on an AP interface asked the other radio to scan as an AP and crashed the Wi-Fi firmware. Channels are now filtered to the radio's own range |
| 0004 (mac80211 AP scan) | backports lacks OpenWrt's patch that allows a scan on an AP interface, so LuCI's Scan returned nothing |
| 0005 (ath12k power down) | At every driver unload and every shutdown the chip wrote by DMA into buffers the host had just unmapped (SMMU write fault; on a host without an IOMMU that is a silent write into freed memory). Cause: the warm-entry register is cleared while the firmware still runs. Fix: reset the chip first. Upstream candidate; its description file sits beside it |

### Measured on the open driver

TCP, laptop on Wi-Fi; the far end was the router itself (iperf3) or a server behind its 2.5G port.

| Setting | Down | Up |
|---|---|---|
| 5 GHz, channel 149, 40 MHz, 802.11be (EHT MCS 11 to 13) | 482 Mbit/s | 547 Mbit/s |
| 5 GHz, channels 52 and 100 (DFS), 40 MHz | 482 to 489 | 561 |
| 5 GHz, channel 44, 40 MHz (another AP on it) | 315 | 425 |
| 5 GHz, channel 36, 40 MHz | 196 to 283 | about 100 before the capability-flag fix; not measured after |
| 2.4 GHz, channel 6, 20 MHz | 153 to 160 | 135 to 140 |

The router's CPU was never the limit in these runs (about 18 % busy). 40 MHz was the owner's choice for their
site; wider channels on the open driver were not measured.

Channel 36 was poor at this site: the AP's transmit side fell back to 20 MHz and a low rate there although
nothing was heard on 36 or 40. The cause is not known.

### Known faults and limits on the open path

- **Never read anything under `/sys/kernel/debug/ieee80211/` on this build.** Reading a station's
  `agg_status` or a key file crashed and restarted the router each time.
- 160 MHz on a DFS channel is refused (the radar detection widths the driver reports stop at 80 MHz).
- No MLO. Not attempted.
- `reboot` with the driver loaded and its firmware crashed hung the unit until the battery was pulled.
  The shutdown hook above avoids it; with a healthy driver a plain reboot is fine.
- Driver reload logs debugfs "already present" lines: something is not cleaned up at unload.
- Notices left alone on the owner's word: "Invalid module id", `HAL_REO_CMD_FLUSH_CACHE` -105, and a firmware
  memory request of an unknown type (type 10, 8192 bytes).
- Calibration: the firmware asks for a calibration data region of about 4.5 MB. The stock system does a cold
  boot calibration at every start. Feeding the open driver the calibration result that stock had saved was
  accepted by the firmware and changed neither rates nor speed. A real cold boot calibration in ath12k is not
  done.
- The driver's interrupts all land on core 0 by default. Spreading them gave no gain on the open driver.
- Deep CPU idle states (switched off by the vendor's command line) were tried: cores slept 90 % of the time,
  LAN ping went from 1 ms to 9 ms, download fell from 480 to 311 Mbit/s, and the unit ran no cooler. Left off.
- Raising the 2.5G uplink port's MTU and then restarting Wi-Fi restarts the whole router (see
  `docs/hardware.md`).

### What is still vendor on this path

- The board file and regulatory file (from the unit).
- The 5.15 kernel it all runs on, with Qualcomm's SMMU, PCIe and MHI code.
- Nothing else: driver, firmware and hostapd are open.

## The Qualcomm stack path (the first to work; its kernel image is kept as a way back)

The stock firmware runs Qualcomm's closed driver (`cnss2`, `qca_ol`, `umac`, `wifi_3_0`) with Qualcomm's
hostapd and scripts. It was made to work under OpenWrt first, and what it needed says a lot about the platform:

- **It needs IPA.** The driver is built to hand packets to Qualcomm's packet engine. With no IPA modules
  loaded the first client frame is a kernel BUG. With IPA loaded but the modem not started, clients join and
  no data flows, because the IPA's microcontroller firmware only loads once the modem runs. So on this stack
  Wi-Fi data depends on the modem being up. The driver's configuration switch for the hand-off did not turn
  it off.
- **Client frames arrive tagged with VLAN 1** when the IPA fast path carries them, and untagged when it does
  not. Which one applies changes at run time and differs per band. Bridging only the tagged or only the
  untagged form leaves one band associated with no traffic. What works: VLAN filtering on the bridge, the
  radio's interface as a member with VLAN 1 as its PVID and tagged egress (`fx-wifi-bridge`).
- A full `network restart` removes the Wi-Fi interfaces and nothing brings them back; two hotplug hooks do.
- The radios must not be taken down with `ifconfig athN down` to move a client: 5 GHz download fell to about
  220 Mbit/s until a full Wi-Fi restart.

Measured on that stack, 5 GHz channel 36 at 160 MHz, through NAT to a server on the 2.5G port:

| Step | Down | Up |
|---|---|---|
| As it comes (all packet work on one core) | 500 Mbit/s | 390 |
| Receive packet steering on all four cores | 720 | 800 |
| Plus the data interrupts spread over two cores | about 1040 | 900 to 1440 |
| Plus 802.11be (needs WPA3) | 1060 to 1100 | 1000 to 1500 |

2.4 GHz, 20 MHz: 120 to 155 down and 160 to 190 up on a crowded channel, 165 to 177 and 175 to 194 on a clear
one.

The same closed stack is why this path cannot be published as an image, and why it was dropped as the default.

## Clients and Wi-Fi 7

The BE200 under Windows 11 only links as 802.11be on a WPA3 network. On WPA2 it links as 802.11ax. Offer
WPA2+WPA3 mixed (`sae-mixed`) if you want Wi-Fi 7 rates from such clients.
