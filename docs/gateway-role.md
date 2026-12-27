# The gateway role: a drop-in internet gateway for a routed network

The port was built to replace a cellular router (a Teltonika RUTM50) as the internet gateway of a house whose
network has its own core: a layer-3 switch that routes the inside networks, speaks OSPF, and carries some
networks as VXLAN tunnels. The FX4200 took that seat on 2026-12-25 and has held it since.

The scripts for it hold no site values. Everything about a site is in one file, `/etc/fx/gateway.conf`
(`src/files/etc/fx/gateway.conf.example`). All addresses in this page are examples.

## The shape

```
 inside networks --- core switch/router --- point-to-point link --- FX4200 --- cellular
   (routed by the core)        OSPF neighbours, optional VXLAN tunnels      NAT, MSS clamp
```

- One wired link to the core on the 2.5G jack, with a small subnet of its own. No DHCP is served on it.
- Cellular is the way out. The core's networks are routed back over the link.
- The LAN jacks and the router's own Wi-Fi network keep a small network of their own. It is the way in for a
  person whatever the uplink does.

## `fx-gateway`

```
fx-gateway show      what "apply" would set; changes nothing
fx-gateway preview   the very settings "apply" would write, made in a copy and printed (keys hidden)
fx-gateway apply     set it; undoes itself after HOLD seconds (300) unless "confirm" is run
fx-gateway confirm   keep it
fx-gateway revert    back to the settings from before "apply"
fx-gateway status
```

What `apply` sets:

| Piece | Setting |
|---|---|
| Uplink | `UPLINK` gets `ADDR`/`MASK`; the wired WAN is taken out of the internet zone |
| Routes back | A static route to each network in `INSIDE` through `PEER`. With OSPF on they stay as the fallback |
| Firewall | A trusted zone "core" on the uplink, forwarded to the cellular zone with address translation |
| No leak | Addresses in `NOLEAK` (the private ranges by default) never leave by cellular. A packet for an inside network whose route is missing is answered "prohibited" at once instead of going to the carrier |
| MSS clamp | TCP segment size capped at `MSS` (1360) both ways on the cellular devices |
| Names | `NAMES`: which inside DNS server answers which domain. `REBIND`: own domains that may resolve to inside addresses |
| Time | Time zone, and NTP served to the inside |
| Tunnels | Optional, below |

Safety built in:

- `apply` is refused while another device on the uplink still answers for `ADDR`. Two gateways with one address
  cannot happen by a slip.
- `apply` goes back by itself after `HOLD` seconds unless confirmed. A mistake cannot lock you out.
- The settings from before are kept and `revert` restores them.

## Why the MSS clamp

The carrier's path passes IPv4 packets of at most 1400 bytes and IPv6 of at most 1420 (see
`docs/cellular.md`), while clients inside believe in 1500. Path MTU discovery does not save every flow. A
clamp of 1360 covers TCP in both families. Non-TCP traffic above the limit is not helped by it.

## OSPF (`fx-ospf`, bird 2)

Optional; on when `OSPF` names an area.

- The router becomes an OSPF neighbour of the core on **one** interface. No other interface ever speaks OSPF.
- It puts the routes the core announces into its table.
- It announces a default route to the core **only while it has a way out itself**: while its best default route
  leaves by a device other than the link to the core. Cellular down means the announcement is withdrawn within
  seconds, and a core with a second gateway moves over by itself.
- Settings with defaults: interface, network type (point-to-point or broadcast), router id, hello and dead
  timers, cost, a plain-text key, which devices count as a way out.

## VXLAN tunnels and Wi-Fi networks on them

Optional. `TUNNELS="10:things 20:home"` with `VTEP` set to the core's tunnel address makes, for each entry,
three ordinary sections of `/etc/config/network`: the interface `vx10` (`proto 'vxlan'`, OpenWrt's package
`vxlan`), a bridge device `br-things` with it as its port, and the network `things` on that bridge. netifd
makes and removes them with the rest of the network settings; LuCI shows them. A name must be free as a
network name (`core` is the uplink's): `show` and `preview` say which entries are left out and why.

Until 2026-12-27 a script of this port (`fx-tunnels`) made the tunnels with `ip link`, outside netifd. It
is gone. State: the new form is in `src/files/` and proven in a virtual router (`networks.md`); the unit in
service still has the old one.

`WIFI` lines put Wi-Fi networks on those networks, or on any other network of the settings. The key of each
is a single line in a root-only file, never in the configuration file.
A `WIFI` line is `network|radio|network name on air|options`. The fourth field is optional and takes any
options of the `wifi-iface`, as `name=value` separated by spaces (`name=` removes one, `name+=value` adds to
a list): `things|2g|Things|multicast_to_unicast=1 isolate=1`. Nothing is added to a line without it.
One option is worth knowing: `multicast_to_unicast=1` (frames for a group or for everyone go to each
client on its own; see `wifi.md` and `networks.md`). Where the DHCP server of a bridged network answers by
broadcast, it helps clients on 2.4 GHz: on a household's access points it stopped small devices from
missing DHCP offers. It is a choice per network and is set only where a line asks for it.
For one day the tool wrote that option onto every tunnel network without being asked, which suited one
household and was no default for everyone; the unit in service still has that version.

Notes:

- The vendor kernel has no VXLAN support. `vxlan.ko` was built out of tree from the same source; all its
  symbols exist in the kernel. It is in the image where OpenWrt's `kmod-vxlan` would put its own.
- **Frame size.** A full frame inside a tunnel is 50 bytes longer than the uplink's. The far end did not
  reassemble the two pieces. `TUNFRAME=1600` lets tunnel packets leave whole through a route setting, and the
  far end's port must accept such frames. Do **not** raise the uplink port's own MTU on this hardware (see
  `docs/hardware.md`).
- A tunnel's inner networks are not routed by this router. They are bridged to the core, which serves them.

## Following the seat: `fx-gateway-auto`

For a router that is carried to the place of the one it replaces, where nobody can type a command:

- While armed, it watches the uplink jack. "This is the seat" means: link up, no DHCP server answering there
  (a bench network has one, a link to a core has none), nobody holding `ADDR`, and `PEER` answering. Four such
  answers in a row (20 seconds) and it runs `apply`, then `confirm` once `PEER` answers from the new address
  and the routes back are there. Otherwise it reverts.
- If the settings are applied when it starts and `PEER` does not answer within 3 minutes, this is not the seat:
  it reverts. A router put back on the bench comes back as a bench router.
- So it never takes the address while the old gateway still has it.
- `arm test` leaves out the DHCP rule, for a rehearsal.

## The trial recorder: `fx-trial`

A recorder for the first days in the seat. It reads and measures and changes no setting.

`fx-trial arm [STARTS] [ipa]` arms it for a number of starts (2 unless given); after the last one it disarms
itself. That limit is there because of what happened without it: left armed after the swap, the recorder ran at
every start of the live gateway, wrote counters to flash every 5 seconds for two and a half hours, ran its
speed tests through the cellular plan, and read the packet engine's debug tables. The vendor's IPA driver prints
several of those tables into the kernel log instead of the file being read, about 3,000 lines in 10 ms, which
pushed everything earlier out of the kernel's buffer, the two warnings of that start included. The tables are
now read only with `ipa` given, by hand, or when there is no internet, and the kernel log as it was is saved
first.

While armed it keeps, on flash so that it survives a restart:

- every 5 seconds: byte, packet, error and drop counters of the cellular and uplink devices;
- every change: the "internet works" verdict, addresses, the default route, whether the core answers;
- every 60 seconds: cellular status, signal, band and cell, temperatures, load, memory, tracked connections,
  firewall counters;
- snapshots, ping runs by packet size, name lookups, download and upload runs;
- when there is no internet after a while: everything that could say why;
- the system log, with identifiers masked when the run ends.

It writes no number that names the SIM or the modem; they are masked on the way to the file. It asks nothing of
the modem while a connection attempt is under way.

## Making the swap

What was learned doing it for real, generalised:

1. **Prove it on a bench first.** A bench trial with test addresses, an OSPF bench test and a swap rehearsal
   found most faults before the house depended on it. One trap: do not reuse the bench network's DHCP address,
   or one in its network, as the test `ADDR`.
2. **Plan for nobody being able to help.** If the person doing the swap gets their own internet through the
   gateway being swapped, then remote help is gone the moment it is unplugged. Everything has to self-apply and
   self-revert, and the way back has to be a written list of physical steps.
3. **Move the SIM with the modem's radio order in mind.** The port keeps the radio off at boot until the
   profile is right (see `docs/cellular.md`).
4. **Keep the old gateway intact and powered down, not reconfigured.** The way back is then: SIM back, cable
   back, power on.
5. **Check from a client, not from the router.** The verdict line of `fx-cellcheck` says whether the router
   has internet; a client inside says whether the house has.

The first attempt failed: the SIM was refused by the network within seconds of the swap and the old gateway
went back in. The second attempt, under two hours later with the profile repaired before radio-on, registered
and stayed. The cause of the first refusal is not established (`docs/open-questions.md`).

In service the unit had internet 89 seconds after power-on.

## Working with a Wi-Fi manager

The port runs standard OpenWrt interfaces (netifd, UCI, ubus, hostapd on ubus), so a manager that speaks those
can run its Wi-Fi like any other OpenWrt AP. In the owner's house that is Aeolus, an open-source Wi-Fi manager
for OpenWrt; the `qrtr` netifd protocol was drafted so that a manager can order cellular among other internet
connections (primary and backup). None of the gateway role depends on a manager.
