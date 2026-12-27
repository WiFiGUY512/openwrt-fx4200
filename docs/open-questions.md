# Open questions

Everything that is unexplained, untested or only assumed. If you can answer one of these, that is the most
useful thing you can add.

## Unexplained events

| Event | What is known |
|---|---|
| **One total stop.** No LAN, no Wi-Fi, no restart; needed a power cycle | Happened once, about 5 minutes after boot, right after taking the wired WAN down and starting the first download over cellular with the wrong aggregation sizes (32000 bytes / 30 packets). Repeating the same steps with the right sizes gave no stop. Cause not proven. No log survived |
| **Transmit watchdog on the cellular device** | "NETDEV WATCHDOG: rmnet_ipa0 (ipa): transmit queue 2 timed out", once, 3.2 hours after a boot, as the live gateway (2026-12-26). No traffic was lost: pings every 30 seconds went on without a miss. All traffic leaves through queue 0; queue 2's fq_codel had sent nothing since boot, and only `tx-2/tx_timeout` counted. Guess, not checked against the driver's source: the vendor driver stops all four queues for a moment (flow control), and the watchdog compares against the last-transmit time of a queue that never sent. Nothing was changed for it |
| **The lower cellular device undercounts what it receives** | After 4 hours as the gateway `rmnet_ipa0` showed 0.63 GB received against 4.08 GB on `rmnet_data0` above it (sent bytes agree within half a percent). Why is not known. The data count reads `rmnet_data0`, which matches what the clients moved; do not read usage from `rmnet_ipa0` |
| **`WARN_ON_ONCE` in `skb_try_coalesce`** | From rmnet's unpacking of grouped packets, under download. Once per boot. No harm seen. Not analysed |
| **The first gateway swap: SIM "illegal"** | 19 seconds after the modem's QMI came up, a SIM that had been working in another router read as "illegal", and the modem camped in limited service on another carrier. No record of which network refused or with what cause. Later the same SIM registered within 2 seconds with (a) the profile's APN corrected and (b) the radio held off until told. A later test showed the old APN alone does not make the SIM illegal on 5G standalone. Candidates still standing: the carrier refusing this device for that line at that moment, the attach profile, or something stock does at start that the port did not. The next step would be a modem signalling trace over DIAG during a short test |
| **5 GHz channel 36 is poor at the test site** | The AP's transmit side falls back to 20 MHz and low rates on 36 with nothing heard on 36 or 40. Other channels are fine. Site or hardware, not known |
| **SSH lockout, once** | After starting five helper programs from one SSH command, the SSH service closed every new connection before the banner, while ping and LuCI worked. Did not recur when the helpers were started detached |
| **Crash on raising the uplink MTU, then restarting Wi-Fi** | SMMU "TLB sync timed out". Seen on two kernels and with both Wi-Fi drivers. Avoided, not understood |
| **A Wi-Fi network on a VLAN, routed, or on a tunnel by OpenWrt's settings has not been on a radio** | The placement follows netifd since 2026-12-27 (`networks.md`) and passed in a virtual router with stand-in interfaces. On a unit: untried, and the unit in service has the scripts from before. Also untried: a tagged frame through each of the two Ethernet controllers at full size |
| **Most Wi-Fi options added 2026-12-26 have not been on a radio** | Fast roaming (802.11r), the address list, `rnr`, `beacon_int`, `noscan`: tested off the unit only (`src/tools/wifilab/`). Does a client roam between this router and an OpenWrt access point? On the unit since that night: the script with `check`, and `multicast_to_unicast` on three networks. Does it stop small devices from missing DHCP offers there? |
| **Is listing mac80211's debugfs safe?** | Only reads of two kinds of file are known to crash (next row). Listing a folder there, or asking for a path that is not there, was never tried, and will not be tried on a unit in service |
| **Reading mac80211 debugfs crashes the unit** | Station `agg_status` and key files, on the backported 6.16 stack. Avoided, not understood |
| **Driver reload leaves debugfs entries** | "already present" lines at the next load of the open Wi-Fi driver |
| **A Qualcomm tool segfaults** | The vendor's Wi-Fi configuration tool crashed on "get" commands under our userland (Qualcomm Wi-Fi stack path). Not explored |
| **Firmware notices on the open driver** | "Invalid module id", `HAL_REO_CMD_FLUSH_CACHE` -105, a memory request of unknown type 10. Left alone |

## Untested

### Boot and recovery

- Whether the unit enforces secure boot on the boot loader stages (fuse state). Not probed, and reading the
  fuse file restarted the unit.
- `qcom-abslot confirm`, `bad` and `try a` on hardware. Only `try b` was written to flash.
- What the boot loader does with an empty slot record.
- The "go to emergency download if the fallback fails too" path. Deliberately not provoked.
- Fastboot: how to enter it, what it allows while locked.
- The GPIO slot switch the boot loader mentions.
- Where the UART console is.
- The `efs2` restore procedure. Written, not rehearsed.
- Whether a stock firmware update closes the way in, and whether it would overwrite slot b.

### Cellular

- **Whether the stock slot turns the radio on by itself when it finds the modem in persistent low power mode.**
- **LTE carrier aggregation read-out.** The QMI message for it is not supported on 5G standalone; it was never
  tried on LTE.
- **Figures for the secondary 5G carriers.** The modem lists two more 5G channels beside the serving one, with
  no signal figures, bandwidth or state for them, and the list did not change between idle and loaded.
  Whether they are aggregated carriers or only configured ones is an inference.
- Carriers other than the one tested. Verizon and AT&T SIMs were never registered on the port.
- LTE-only and non-standalone 5G operation.
- The router-side CLAT on a real IPv6-only carrier (bench only).
- QMAPv5 with checksum offload, as stock uses. The port runs QMAP v1.
- Band locking and cell locking.
- Dual SIM dual standby. The firmware has it; it is switched off in settings.
- eSIM: none was seen, the question is not closed by one look.
- External antennas: the slide switch is known, the gain with real antennas was not measured.
- Using the IPA hardware to accelerate routed traffic. The engine is loaded but nothing uses it for that.
- A long soak under load on cellular. The 8 hour soak was before cellular worked.
- Non-TCP IPv4 packets above 1400 bytes are lost; nothing handles that case.
- Sending a text message (reading works, `docs/cellular.md`; the send path is written and has not been tried
  on a live SIM), deleting or marking messages, voice, USSD.
- LTE cell parsing in `fx-radio` (the unit has only been on 5G standalone since the tool was written).
- Three settings found by reading (`src/files/etc/sysctl.d/20-fx-gateway.conf`), applied on the running unit on
  2026-12-26 and then read from the file at a restart. Before the restart: 1.56 million packets from the modem
  after the first setting with no new drop. After it: none in the first 750,000, no "fail on netif_receive_skb"
  line, and the first start on which the `br_nf_local_in` warning did not come at its usual time (about 474 s).
  Then a run under load, the same night: 600 MB down in about 10 s (450,000 packets from the modem, near
  480 Mbit/s) and 60 MB up at 48 Mbit/s. Not one packet dropped at the modem's device, none in the per-core
  backlog, no "fail on netif_receive_skb" line, no warning. One night and one restart; a week is still owed.
  - A larger receive backlog. 0.5 % of packets from the modem were dropped in bursts during speed tests with
    the kernel default of 1000: `rx_dropped` on `rmnet_data0` equals the "dropped" column of
    `/proc/net/softnet_stat` summed over the cores, and it stands still between bursts. The vendor's own
    software sets 10000. Expected, not yet shown: that the kernel's "fail on netif_receive_skb" lines stop too.
  - Bridge netfilter calls off. The vendor kernel has `br_netfilter` built in, so the three
    `net.bridge.bridge-nf-call-*` switches default to 1 and every bridged frame crosses the firewall hooks
    (OpenWrt sets them 0). That path raised one `WARNING ... br_nf_local_in` per boot on IPv6 multicast; the
    upstream stable tree changed that function for exactly this ("skip conntrack input hook for promisc
    packets", present from 5.15.157; this kernel is 5.15.153).
  - `fq_codel` as the default queue. The vendor kernel's default is `pfifo_fast`. Put on the running devices with
    `tc` first (a script that takes it off again by itself if a link stops answering), then by default at the
    restart. One trap: a device takes the default at the moment it first comes up, and preinit brings the first
    LAN port up for failsafe long before the sysctl files are read, so that port kept `pfifo_fast` at every start.
    `src/files/etc/init.d/fx-queues` gives such ports the default afterwards (on the unit since 2026-12-26: it
    changed that one port and left 14 queues `fq_codel`, none `pfifo_fast`; not yet seen through a restart).
    `tc-tiny` installs from the official feed without `kmod-sched-core`: the schedulers are built into this
    kernel.
- **Delay under load is the carrier's queue, not the router's.** Measured with pings to three hosts once a
  second from the router while a transfer ran, `fq_codel` on every device:

  | | Idle, median | Loaded, median | Loaded, worst | Lost |
  |---|---|---|---|---|
  | Upload, 48 Mbit/s for 10 s | 38 ms | 55 ms | 161 ms | 0 |
  | Download, about 480 Mbit/s for 10 s | 33 ms | 64 ms | 502 ms | 0 |

  During both, the queue on the cellular device dropped nothing and marked nothing: it never filled, because
  the router hands packets to the modem as fast as they come. The packets wait in the modem and at the
  carrier, where the router has no say. The only cure a router has is to shape a little below the rate the
  link really gives, so that the queue forms where `fq_codel` can manage it; on a cellular link that rate
  moves with the signal. Not tried on the unit: it wants a trial where a wrong rate costs nobody their evening.

- **Band changes beyond the first.** One was made on the unit (5G held on the band in use: no drop). Not
  known: whether the SDX72 holds a band list "until restart" or stores it at once, how long the modem is off
  the network when the band in use is taken away, whether the data session returns by itself then, whether the eight LTE bands outside the stock list work on this
  hardware, and whether a carrier's settings file puts its own list back at the modem's next start
  (`bands.md`, "Not known yet").
- **The support file on another router.** Its hiding was checked against one router's own values. Other
  daemons, other log shapes: unknown. Its `README.txt` counts what was hidden; read the file before sending.

### Wi-Fi

- Wider than 40 MHz on the open driver (80 and 160 MHz were only measured on Qualcomm's stack).
- 160 MHz over DFS channels: refused by the open driver today.
- MLO between the two radios.
- Cold boot calibration in ath12k for this board, and whether its absence costs range.
- The real MAC addresses.
- Range, many clients, long soak with clients on the open driver.
- After the unit went into service as a gateway, no Wi-Fi client had joined its own networks in the first five
  minutes. Not followed up.
- Wi-Fi as a WAN (station mode), mesh, WDS.

### GNSS

- How long a first fix takes from cold in general. One fix was seen, at 606 seconds indoors; shorter sessions
  and one earlier ten-minute session gave none.
- Assistance data (XTRA) injection.
- Outdoors or with a window.
- Why the receiver restarted itself cold once while two listeners ran.
- GPS as the router's time source over days. It is switched on on the unit since 2026-12-26 (stratum 1,
  `docs/gps-and-time.md`). How it holds over days, through a loss of the sky and through the receiver starting
  itself anew is not known yet.
- Which is closer to true time, the receiver or internet servers over cellular. They sat about 8 ms apart;
  see `docs/gps-and-time.md`.
- How often satellite time is lost indoors over days. In one 90-minute record the fix and satellite time held
  for the last 80 minutes without a break.
- Whether there is a pulse-per-second signal anywhere.
- Whether the receiver can use the external antenna ports.

### Hardware

- Battery run time, and behaviour when the battery runs out.
- The screen's automatic switch-off: the service's record shows it after 10 minutes; not watched on the glass. The
  Data and Time pages have not been seen on the glass either, and the program built with the regenerated
  letter tables has not run on the unit.
- The proximity sensors and what stock does with them (likely transmit power back-off).
- USB host mode (needs a driver for the USB-C controller chip).
- The Ethernet PHY core supply voltages (0.7 V and 1.05 V in the vendor tree for the same part).
- Thermal behaviour in a hot place. Idle is about 47 C.
- The full pin map.

### Native port

Everything. It has never booted. The list of what the first boot must answer is in `native/FIRST-BOOT.md`.

## Assumptions worth checking

- "SDX72 and SDX75 are one chip for the kernel's purposes." Taken from Qualcomm's own tree; every address
  compared so far agreed, apart from the memory map differences noted in `docs/hardware.md`.
- "The vendor did not program its own secure boot key." Suggested by certificate names only.
- "24 bits number the tower" for the tested carrier's 5G cell identities. A common choice, not confirmed
  against a known tower.
- The signal thresholds used for the light colours and the good / fair / weak colours on the pages are our
  own estimates.

- Speed readings: does the steering rule for `rmnet_data0` act at a real start-up, and does it raise what
  computers behind the router get, not only downloads that end on the router?

## Questions for other owners

- Does re-signing the unmodified stock boot image with the public sample key reproduce the stock signatures on
  your unit and firmware version?
- Does a carrier-branded unit (not unlocked) differ in partitions or boot loader?
- Which firmware versions still allow the way in?
- Has anyone found the UART?
