# Cellular: the modem without Inseego's software

The modem is part of the SDX72. On stock it is run by Qualcomm's QCMAP and `netmgrd` and by Inseego's own
services. The port uses none of those. This page says what replaces them and the exact settings that made data
flow. Carrier used for every measurement: T-Mobile in the US, 5G standalone.

State: works since 2026-12-25. The unit has been the internet gateway of a house since that night.

## What still comes from the stock firmware

The port is not free of vendor software on the cellular side:

- Kernel modules: Qualcomm's IPA driver set (`gsim`, `ipam`, `ipanetm`, `rndisipam`, `ecmipam`, `ipa_clientsm`),
  `rmnet_core`, `smem-mailbox`, `smcinvoke`.
- Helper programs the modem waits for while it starts: `tftp_server` (file service), `time_daemon`,
  `diag-router`, and `ipacm`. `rmt_storage` and `qseecomd` are started too and exit by themselves; the modem
  stayed up without them.
- The modem firmware, mounted read-only from the unit's own partition.

These closed programs are linked against the stock C library. With OpenWrt's library several of them crash, so
they are run through the stock loader with the stock libraries first (`fx-stock` in `src/files/`).

The native port (`docs/upstream-plan.md`) replaces the helpers with open ones (`tqftpserv`, in-kernel QRTR) and
the IPA modules with mainline's driver. That is drafted, not run.

## Starting the modem

Order that works (`fx-up`):

1. **Helpers** (`fx-modem-helpers`): the service users Qualcomm's programs look up by name, a `/data` tree of
   our own seeded once from a read-only mount of the stock data volume, the `by-name` partition links, the two
   small kernel modules, `/persist` mounted read-only, then the helper programs.
2. **IPA** (`fx-ipa-up`): load the modules, wait for `/dev/ipa`, write `ipsec` to it as stock does.
3. **Modem** (`fx-modem-up`): attach the UBI device of `modem` or `modem_b` for the running slot, mount its
   volume 0 read-only on `/firmware`, add `/firmware/image` to the kernel's firmware search path, then
   `echo start > /sys/class/remoteproc/remoteproc0/state`.
4. **`ipacm`**, with its output sent to `/dev/null` (it wrote 3 MB a minute to `/tmp` otherwise).

What goes wrong without each piece:

- No helpers: the modem starts, then dies 40 seconds later ("DOG detects stalled initialization"), and the IPA
  teardown that follows resets the whole router.
- `tftp_server` needs the stock `/system/rfs` tree of symlinks and a writable `/data/persist/rfs`.
- `time_daemon` sets the system clock from the modem's clock. Until NTP answers, every boot starts at the same
  stale time, so use uptime in logs.
- The IPA's own microcontroller firmware only loads after Linux has started the modem. Qualcomm's Wi-Fi driver
  needs it too (see `docs/wifi.md`).
- The kernel's firmware search path on this kernel is a comma list. Add to it; do not overwrite it.

A modem-only restart works and does not disturb Wi-Fi or the wired ports: stop the remoteproc, start it again,
redo the data path, tell the modem to go online. The modem itself is back in about 7 to 12 seconds and the
cellular link is down for about 15; the page allows a minute for the whole job, with the reconnect and the
internet test after it. `fx-modem restart` does it.

The QMI request "set operating mode: reset" does **not** restart the modem on this system. It leaves it in
"offline" until the router restarts. On stock some vendor service must act on the request; nothing of ours does.

## Talking to the modem

### QMI over QRTR

The modem is QRTR node 3. OpenWrt's own `qmicli` (libqmi 1.32.4 from the 23.05 feed) works unchanged with
`--device=qrtr://3`. The port keeps it with its own libraries in a private directory (`fx-qmi`) because
installing OpenWrt's glib into `/usr/lib` would overwrite copies the Qualcomm programs use.

One trap: over QRTR a QMI client ends when the process that made it ends. A data session belongs to its client.
So a session needs `qmi-proxy --no-exit`, something that keeps the proxy's connection open, and a `qmicli`
that stays alive. The netifd protocol handler does this.

`src/tools/fxq.h` is a small QMI-over-QRTR client of our own, with no libqmi: service lookup through the QRTR
control port, request and answer framing, TLV helpers. `fx-loc`, `fx-radio`, `fx-sms` and `fx-band` are built
on it. `fx-band` is the one that changes something in the modem: the lists of bands it may use (`bands.md`).

Blind probing of QMI message numbers on a live modem is not safe. Some messages act without arguments. Ask
only numbers known to be "get" requests.

### AT commands

`/dev/at_mdm0` answers AT commands (`/dev/smd7` and `/dev/smd8` too). No baud rate applies. The helper `fx-at`
sends commands and collects the answer; the light service uses `/dev/smd7` so that it never shares a channel.
No AT command switches SIM slots; the QMI UIM service does (`--uim-get-slot-status`, `--uim-switch-slot`).

## The data path: IPA + rmnet

This was the hard part. On stock, `netmgrd` tells both the kernel's IPA driver and the modem about the
"embedded" data path. Without that:

- `qmicli --wds-bind-mux-data-port` answers QMI error "Internal".
- The kernel logs `ipa3_tx_dp pipe 2 not valid` when the rmnet device is up.

The open replacement is `fx-rmnet` (C, `src/tools/fxrmnet.c`) and `fx-datapath` (shell). The steps, in order:

1. **Ask the IPA driver for its pipes.** `RMNET_IOCTL_EXTENDED` (0x89FD) on `rmnet_ipa0`, operations
   `GET_EPID` (0x03) and `GET_EP_PAIR` (0x10). On this unit: endpoint id 1, pipes 2 and 30.
2. **Tell the modem which pipes carry data.** QMI DPM "open port": endpoint type embedded, interface number =
   the endpoint id, rx and tx ids = the pipe pair.
3. **Agree the packet format with the modem.** QMI WDA "set data format": link layer raw IP, QMAP in both
   directions, downlink aggregation **8192 bytes and 10 packets**, for the same embedded endpoint.
4. **Open the pipes on the Linux side.** Same ioctl:
   - `SET_INGRESS` (0x07) with flags MAP (bit 1), DEAGGREGATION (bit 2), DEMUX (bit 3) **and AGG_DATA (bit 5)**,
     aggregation size 8192, count 10;
   - `SET_EGRESS` (0x06) with MAP (bit 1) and MUX (bit 3);
   - `ADD_MUX_CHANNEL` (0x05): mux id 1 named `rmnet_data0`.
5. **Make the session's network device.** Load `rmnet_core`, then
   `ip link add link rmnet_ipa0 name rmnet_data0 type rmnet mux_id 1`.
6. **Switch on deaggregation in rmnet itself.** `IFLA_RMNET_FLAGS` = 3 (1 = take grouped packets apart, 2 = act
   on the modem's own commands) on `rmnet_data0`. iproute2 6.3 cannot set it, so `fx-rmnet flags` sends the
   netlink message itself.

All of it must be done again after the modem restarts. A pipe that is already open answers `EINVAL`; treat
that as "open already".

### The three faults that cost the most time

| Missing or wrong | Symptom |
|---|---|
| Ingress flag AGG_DATA (bit 5) not set | Kernel BUG in `ipa3_wan_rx_pyld_hdlr` at the first packet from the modem: the driver reads each buffer as packet status |
| rmnet deaggregation flag not set on `rmnet_data0` | Only the first packet of each group arrives. Pings and uploads work, downloads crawl at about 1 Mbit/s |
| Aggregation asked as 32000 bytes / 30 packets | The driver's receive buffers are 8192 bytes. Use stock's own figures: 8192 / 10 |

Still plain QMAP version 1 with no checksum offload. Stock uses QMAPv5. Worth a second look for speed.

## Sessions: IPv4, IPv6 and packet sizes

- Bind a WDS client to the data port: mux id 1, endpoint type embedded, interface number = the endpoint id.
- Two clients can be bound on the same mux, one per address family, and both sessions run side by side.
- **IPv6 needs one extra request first.** The modem refuses an IPv6 start ("InvalidIpFamilyPreference")
  unless "set IP family = 6" was sent on that client before.
- A bare "start network" on a SIM the carrier refuses hangs without an answer. Give every question a time limit.

On the carrier tested, the bearer is IPv6 and the modem hands out the IPv4 address 192.0.0.2: the modem itself
does the IPv4-over-IPv6 translation.

**Packet size.** The modem reports MTU 1500. That is wrong for this carrier:

| Family | Largest packet that passes |
|---|---|
| IPv6 | 1420 bytes |
| IPv4 (through the modem's translation) | 1400 bytes |

Larger packets vanish without any error. The handler sets the device MTU to these figures when it sees a
192.0.0.x address or an IPv6-only session. In the gateway role a TCP MSS clamp of 1360 covers TCP; non-TCP
IPv4 packets over 1400 bytes that may be fragmented are still lost.

**IPv6 routing and `CONFIG_IPV6_SUBTREES`.** netifd installs the IPv6 default route of such an interface with a
source prefix. A kernel built without `CONFIG_IPV6_SUBTREES` refuses a route with a source. Our kernel build
lacks the option, so the interface carries `option sourcefilter '0'` for now. The fix is to switch the option
on in the next kernel and drop the setting.

## APN and profile handling

- The modem has one profile, which is also the LTE attach profile. It came with a factory APN that is not the
  test carrier's.
- The stock modem service rewrites profile 1 per carrier, choosing by the SIM's ICCID prefix from a table in
  the stock root file system. The port has no such table. Stock never uses the modem's PDC carrier
  configurations; the PDC list is empty on this unit.
- What works: the handler sets profile 1's APN from the interface's `apn` option **before the radio is
  switched on**, and the modem is kept in persistent low power so that the radio is off at boot until then.
- With that order the SIM registered on 5G within 2 seconds on the bench.

Whether the APN, the radio order, or something else caused the one failed first attempt is not separated. See
`docs/open-questions.md`.

## Persistent low power mode

The modem's operating mode "persistent low power" survives restarts: the radio stays off at every boot until
something sends "online" (`fx-qmi --dms-set-operating-mode=online`). In that state, and after a modem-only
restart, the mode reads back as "shutting-down" until it is told to go online.

The port keeps the modem in this mode on purpose. It gives the handler time to check the SIM and repair the
profile before the first attach.

Not tested: whether the stock slot switches the radio on by itself when it finds the modem in this mode. If
you go back to stock and have no service, this is the first thing to check.

## The netifd protocol handler

`src/files/lib/netifd/proto/qrtr.sh` with `src/files/usr/sbin/fx-cell` make an ordinary OpenWrt interface:

```
config interface 'wwan'
        option proto   'qrtr'
        option device  'rmnet_data0'
        option apn     'internet'       # your carrier's
        option pdptype 'ipv4v6'
        option metric  '20'
```

Design rule the owner set: every step names itself and says why it failed in plain words, and every wait has a
stated limit. Limits in use: 120 s for the modem to answer, 30 s for the SIM, 120 s for registration, 60 s for
the session, 15 s for any single question.

Around it:

- `fx-cellwatch` (procd service): netifd tries a refused modem once and then stays quiet, so this retries with
  a pace per error code. It never retries a PIN, PUK or carrier-lock refusal. A refused SIM is retried after
  10 minutes, doubling to 60. History with times is kept on flash in `/etc/fx/cell-history` (64 kB cap).
- `fx-cellcheck`: once connected and again after 5 minutes it sends real traffic bound to the cellular device
  and writes one line: "internet works over cellular: yes" or "no, because ...".
- `fx-control`: what the LuCI Cellular page calls (`docs/luci-pages.md`).

## 464XLAT on the router

For a carrier that gives IPv6 only and no modem-side translation, the port has its own CLAT:

- `fx-clat`: Jool's `jool_siit` in a network namespace named "clat", a veth pair, the device `clat0` with
  192.0.0.4 and gateway 192.0.0.1 on the router's side.
- A hotplug script starts it when a `qrtr` interface comes up without an IPv4 address. The translation prefix
  is found by asking the carrier's DNS for `ipv4only.arpa`, falling back to 64:ff9b::/96.
- Jool needs `lowest-ipv6-mtu` set, or it fragments at its default of 1280.
- The stock firmware ships Jool 4.1.12 kernel modules; they load on our kernel. The user tools must match.

Proven on a bench with a made-up IPv6-only carrier (ping, 1400-byte packets, TCP transfer, a LAN client through
the firewall, clean stop). Not exercised on the real carrier, which did not need it.

## SIM slots and refused SIMs

- Two physical slots, switched over QMI. The modem uses slot 1 unless told otherwise.
- A SIM whose account is suspended reads as present and ready, then every attach is refused
  (`+CEER: EMM attach failed`; `+CEREG: 2,3`; the SIM application state becomes "illegal"). That is the
  account, not the port.
- With no usable SIM the modem camps in limited service on whatever network it finds. What it camps on says
  nothing about the home carrier's signal.
- Dual SIM dual standby: the firmware is a multi-SIM build, but the unit runs as single SIM (one active slot).
  Enabling standby on both would be a write to the modem's settings store. Not tried.

## Measured

| Where | Signal | Result |
|---|---|---|
| Bench, internal antennas | RSRP -95 dBm | IPv4 130 to 160 Mbit/s down, about 28 up; IPv6 150 to 210 down |
| In service (a better spot) | RSRP -84 dBm, SNR 30 dB | IPv6 354 Mbit/s down with 4 streams |
| Cold start on the bench | | Registered 43 s and session up 49 s after power-on |
| Cold start in service | | Internet 89 s after power-on |

For comparison, a Teltonika RUTM50 with its own antennas at the in-service spot, same SIM, read earlier the
same evening: 5G standalone on n41 with n25, RSRP -80 dBm, SINR 30 dB, about 270 Mbit/s down (measured through the
house network, so not a like-for-like figure).

## Reading the radio: QMI NAS on the SDX72

`fx-radio` (`src/tools/fxradio.c`) reads, never writes. What was learned about this modem's answers:

- **Cell location (0x43), TLV 0x2f** is the 5G serving cell: network (3 bytes), tracking area (3 bytes, high
  byte first, unlike everything else), cell identity (8 bytes, 36 bits used), then the physical cell id at
  offset 14 and RSRQ, RSRP, SNR in tenths at offsets 16, 18, 20.
- **RF band information (0x31), TLV 0x12** carries a channel width code per radio.
- **Message 0xD2** is in no public list. On the SDX72 it answers with the 5G channel numbers in use (TLV 0x1c:
  a count, then 32-bit numbers). On the test carrier it listed the serving 100 MHz n41 channel and two more,
  most likely aggregated carriers. It gives no signal figures for them, and the list did not change between
  idle and loaded.
- **LTE carrier aggregation (0xAC)** and 0x5A are not supported while on 5G standalone. Untested on LTE.
- **Tower and sector.** A 5G cell identity is 36 bits. The carrier chooses how many of them number the tower
  (22 to 32); 24 is the common choice and the tool's default, with a small table for carriers known to differ.
  For LTE the identity is 28 bits: the upper 20 are the tower, the lower 8 the cell on it.

## Text messages: QMI WMS on the SDX72

The message service is QMI service 5, found over QRTR like the others. Two requests are enough to read
everything (`src/tools/fxsms.c`); both answered on this modem with nothing else set up first.

| Message | Request | Answer |
|---|---|---|
| List messages (0x0031) | TLV 0x01: storage, 1 byte (0 SIM, 1 modem). TLV 0x10: kind, 1 byte (0 received and read, 1 received and not read, 2 sent, 3 written and not sent). TLV 0x11: mode, 1 byte, 1 for GSM/LTE/5G | TLV 0x01: a 32-bit count, then per message a 32-bit index and a kind byte |
| Raw send (0x0020) | TLV 0x01: format byte (6), 16-bit length, the message | TLV 0x01: 16-bit message reference |
| Raw read (0x0022) | TLV 0x01: storage byte + 32-bit index. TLV 0x10: mode, 1 | TLV 0x01: kind byte, format byte (6 = an ordinary message), 16-bit length, the stored bytes |

The stored bytes are the service centre's address (one length byte, then that many bytes) followed by the
message exactly as the network delivered it (3GPP TS 23.040). The tool decodes that itself: the sender as a
number or as a name, the service centre's time stamp with its zone, 7-bit text with the second character table,
16-bit text with characters outside the basic plane, and the header that says which part of a long message
this is. A raw read does not change a message's kind: "not read" stays so.

Sending is written and not yet tried on the unit: raw send (0x0020) with TLV 0x01 = format byte 6, a 16-bit
length, and the message with a zero byte in front (use the service centre the SIM names). The answer's
TLV 0x01 is the message's reference; on a refusal TLV 0x10 carries the network's cause.

Not explored: deleting (0x0024), the "new message" report, and where this carrier keeps voicemail notices.

## Kernel-side notes

- The IPA hardware is loaded and carries the modem's data, but nothing uses it to accelerate routing. The
  vendor kernel has no netfilter flow offload (`NF_FLOW_TABLE` is off).
- Receive packet steering on the rmnet devices spreads the work over the cores: `fx-tune` for `rmnet_ipa0`
  at start-up, `etc/hotplug.d/net/20-fx-rps` for `rmnet_data0`, which is made later and had been left on
  core 0 alone until 2026-12-26 (311 against 579 Mbit/s for a download ending on the router; see
  `speed-readings.md`).
- One `WARN_ON_ONCE` in `skb_try_coalesce`, from rmnet's unpacking, shows under download. No harm seen.
- Qualcomm's own conntrack sysctl warns once for every new network namespace (the CLAT makes one). Harmless;
  a one-line patch is in `src/patches-vendor-kernel/`.
