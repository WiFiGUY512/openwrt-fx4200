# Any Wi-Fi network on any network, any port as access or trunk

The aim: this unit is a general OpenWrt box. Nothing in the port may be shaped to one household. A choice
is a setting, a default is what stock OpenWrt does, and the way to say what you want is OpenWrt's own
`/etc/config/network` and `/etc/config/wireless`, by hand or in LuCI.

This page maps the common wishes to settings and says, for each, what was proven and where. "Lab" means
`src/tools/netlab/run.sh`: a real OpenWrt 23.05.4 with its real netifd, this port's real Wi-Fi handler, and
stand-in interfaces in place of a radio. "Unit" means on the FX4200 itself.

State, 2026-12-27: everything below is in `src/files/` and passed in the lab. It is **not** on any unit yet.
The unit in service still runs the scripts from before: Wi-Fi placed by the rule "network `lan` is `br-lan`,
any other name N is `br-N`", and tunnels made by a script of this port (`fx-tunnels`, retired that day).

## How a Wi-Fi network finds its place

The `network` option of a `wifi-iface` names a network of `/etc/config/network`. What that network is
decides the rest, exactly as on any OpenWrt device:

| The network named is | The Wi-Fi interface goes | Who puts it there |
|---|---|---|
| on a bridge device (`br-lan`, or one of your own) | into that bridge | netifd |
| on a VLAN of a bridge (`br-lan.20` with `bridge-vlan` sections) | into the bridge, as an untagged port of VLAN 20 | netifd |
| not on a bridge and without a device (address and DHCP of its own) | nowhere: the Wi-Fi interface becomes that network's device, a routed network | netifd |
| on a plain device of its own (a port, a VLAN device) | netifd does not bridge it and says so in the log | nobody |
| not in the settings, or no `network` option at all | attached to nothing | |

netifd does all of the attaching. Nothing of this port puts a Wi-Fi interface anywhere.

Two pieces make this work with a driver netifd has no script for:

- The handler (`lib/netifd/wireless/fxopen.sh`) asks netifd for the bridge of each network before the radio
  starts and notes it for `fx-wifi-open`, which writes hostapd's `bridge=` line from it. hostapd needs that
  line to hear key exchanges that arrive on the bridge.
- `fx-wifi-open` can also work the place out from the settings by itself (`fx-wifi-open net NAME` prints
  it). That is what `check` and the tests use, and what applies when the script runs without netifd.

`fx-wifi-bridge`, which used to put every Wi-Fi interface into a bridge and force VLAN filtering on it, does
nothing on the open driver any more. With Qualcomm's own driver (the way back, see `wifi.md`) netifd does
not know the radios, and there the old rule stays.

`fx-wifi-open check` names a `network` that is not there, one that sits on a plain device, and a second
network on one `wifi-iface` (OpenWrt takes several, this script the first).

## The wishes

### Wi-Fi to a VLAN

```
config device
	option name 'br-lan'
	option type 'bridge'
	list ports 'eth0'
	list ports 'eth2'

config bridge-vlan
	option device 'br-lan'
	option vlan '1'
	list ports 'eth0:u*'
	list ports 'eth2:u*'

config bridge-vlan
	option device 'br-lan'
	option vlan '20'
	list ports 'eth0:t'

config interface 'cameras'
	option device 'br-lan.20'
	option proto 'none'
```

and `option network 'cameras'` on the `wifi-iface`. Lab: netifd put the Wi-Fi interface into the bridge as
an untagged port of VLAN 20 only, the wired port carried 20 tagged, and a second Wi-Fi network sat in
VLAN 10 beside it. Unit: not tried on a radio. The kernel in use has 802.1Q and bridge VLAN filtering built
in.

A bridge of its own with a tagged device as its port (`list ports 'eth0.30'`) does the same without
`bridge-vlan`.

### Wi-Fi to a VXLAN tunnel

OpenWrt's own settings, from its package `vxlan`, which is in the image:

```
config interface 'vx77'
	option proto 'vxlan'
	option peeraddr '192.0.2.10'
	option vid '77'
	option port '4789'

config device
	option name 'br-far'
	option type 'bridge'
	list ports 'vx77'

config interface 'far'
	option device 'br-far'
	option proto 'none'
```

and `option network 'far'` on the `wifi-iface`. Lab: netifd made the tunnel, put it and the Wi-Fi interface
into the bridge, and gave the handler the bridge's name. Unit: not tried in this form. The same tunnels,
made by hand with `ip link`, have carried a household's Wi-Fi networks on one unit since 2026-12-25, so the
kernel side is known to work.

Things to know:

- **The kernel module.** Qualcomm's kernel configuration has VXLAN off. The module is built for the kernel
  in use (`docs/building.md` 2.9) and is in the image with its load line, where OpenWrt's `kmod-vxlan` would
  put its own. On a unit installed before 2026-12-27, `opkg install vxlan` wants `kmod-vxlan` from a feed
  that has no module for this kernel: the image is the way to get it.
- **Frame size.** A full frame inside a tunnel is 50 bytes longer than outside. `option mtu '1500'` on the
  tunnel keeps a normal frame size for the clients; the packets that carry them are then up to 1550 bytes.
  Either the path takes pieces, or a route to the far end allows the size
  (`config route` with `option mtu '1600'`), and the far end's port accepts such frames. Leave `tunlink`
  out in that case: bound to a port, a tunnel may not be larger than the port's size less 50. Do not raise
  a port's own MTU on this hardware (`hardware.md`).
- **One far end.** `option learning '0'` with `peeraddr` sends everything to that one address. Several far
  ends are `vxlan_peer` sections, as in OpenWrt's documentation.
- **Broadcast and small 2.4 GHz devices.** netifd switches a bridge port's multicast-to-unicast on for
  every access point port it adds (seen in the lab). That switch acts on groups the bridge has learned. A
  frame to the broadcast address, such as a DHCP offer from a server that answers by broadcast, is not one
  of them. hostapd's own setting covers those, and it is written only where the `wifi-iface` has
  `option multicast_to_unicast '1'`. It is a choice per network, never a default of this port.

`fx-gateway` writes exactly these sections for each entry of `TUNNELS` (`gateway-role.md`); it is a
convenience, not a requirement.

### Wi-Fi straight out the cellular

A routed Wi-Fi network: no bridge, no wire.

```
config interface 'guest'
	option proto 'static'
	option ipaddr '192.168.50.1'
	option netmask '255.255.255.0'
```

`option network 'guest'` on the `wifi-iface`, a DHCP pool for `guest` in `/etc/config/dhcp`, and a firewall
zone for `guest` that forwards to the zone holding the cellular network (`wan` on a fresh install, which
holds `wwan` and `clat`) and to nothing else. Lab: the Wi-Fi interface became the network's device and
carried its address, in no bridge. The DHCP and firewall parts are plain OpenWrt and were not part of the
test. Unit: not tried on a radio.

### Every port as an access port or a trunk

There is no switch chip. Each socket is a network device of its own (`eth0` to `eth3`, and `usb0` for the
USB port), so a port's role is only where the settings put it:

| Wish | Settings |
|---|---|
| Access port of the LAN | a port of `br-lan` (three sockets and USB on a fresh install) |
| Access port of a VLAN | `list ports 'ethN:u*'` in that `bridge-vlan` |
| Trunk | `list ports 'ethN:t'` in each `bridge-vlan` it carries, with `:u*` on the one that is untagged, if any |
| A routed port (a second uplink, a link to a core) | an `interface` with `option device 'ethN'`, taken out of the bridge |
| One VLAN of a port, routed | `option device 'ethN.30'` |
| The uplink socket as a LAN port, or a LAN socket as uplink | move the device between `wan` and the bridge's ports |

Lab: a wired port with VLAN 10 untagged and VLAN 20 tagged, by netifd, read back from the bridge. Unit: a
VLAN device was made on a LAN socket and removed again (2026-12-27); no tagged frame has crossed a socket
of the unit, and the two kinds of Ethernet controller (see `hardware.md`) may differ. Tagged frames are four
bytes longer than the port's 1500: whether each controller passes them at full size is not known.

### A Wi-Fi line's options in the gateway tool

`fx-gateway` (the optional whole-house role, `gateway-role.md`) used to write one fixed option onto every
tunnel network. A `WIFI` line now has a fourth field with any options of the `wifi-iface`:

```
WIFI="things|2g|Things|multicast_to_unicast=1
home|5g|Home|encryption=sae-mixed ieee80211w=1 ieee80211r=1
guest|2g|Guests|isolate=1 hostapd_bss_options+=ap_max_inactivity=600"
```

`name=value` sets, `name=` removes, `name+=value` adds to a list. The line's own fields (`ssid`, `network`
and the like) cannot be set this way. An empty field adds nothing.

## Where this still differs from a normal OpenWrt router

The measure is simple: it should be no different from any OpenWrt access point and router that has a
cellular interface. Out of the box it nearly is: a LAN bridge on three sockets and USB, `wan` on the fourth
socket, `wwan` as the cellular network, the usual firewall zones, Wi-Fi in `/etc/config/wireless`. What is
still this port's own, and where each piece is meant to go:

| Still our own | Why it exists | The way back to normal |
|---|---|---|
| `fx-wifi-open` writes the hostapd files, not OpenWrt's mac80211 scripts | The open driver runs on a vendor kernel with an older OpenWrt beside a newer hostapd; OpenWrt's scripts for one do not fit the other | OpenWrt's own scripts, with the move to a newer userland or the native kernel (`upstream-plan.md`). Until then: same option names, same placement, and `check` says what it cannot do |
| The VXLAN kernel module is our build, not OpenWrt's `kmod-vxlan` | The vendor kernel is not an OpenWrt kernel | Gone with the native kernel, where `kmod-vxlan` is the ordinary package |
| `fx-wifi-bridge` | Qualcomm's own Wi-Fi driver, kept as a way back, is unknown to netifd | Idle on the open driver. Goes when the vendor driver's kernel image is dropped |
| `multicast_to_unicast` also writes hostapd's line of that name | Found that way on OpenWrt's development scripts; on 23.05 it is the bridge port switch alone | Follows whichever OpenWrt scripts replace `fx-wifi-open` |
| `proto qrtr` for the cellular network | The modem is reached over QRTR, and the OpenWrt release in use has no protocol handler for that | Written to sit beside `qmi` and `mbim` as one more handler; meant for upstream (`upstream-plan.md`) |
| `fx-gateway` | A convenience for one role (the unit behind a routed core) | Optional. It only writes ordinary settings; nothing else needs it |

## What is missing

Stated so nobody has to find out the hard way.

| Wish | State |
|---|---|
| A different VLAN per client (RADIUS or per-password VLANs) | Not made by `fx-wifi-open`. hostapd can |
| Enterprise networks (WPA-EAP), OWE | Refused by `fx-wifi-open check` with a reason; see `wifi.md` |
| Client mode, mesh, WDS | Refused the same way: access points only |
| One Wi-Fi network on several networks | The first is used |
| VXLAN by OpenWrt's settings on a unit | In the image since 2026-12-27; proven in the lab only |
| WireGuard | The kernel was configured for it as a module, but the module was never built |
| macvlan, bonding, VRF, GENEVE, PPPoE, MPLS, the CAKE queue | Not in the kernel in use (read 2026-12-27). All are switches of the kernel build in `docs/building.md` |
| Present in the kernel in use | 802.1Q, bridge VLAN filtering, IGMP snooping, VXLAN (module), veth, dummy, tun/tap, GRE and GRETAP, IPIP, SIT, ip6 tunnels, IFB, fq_codel, HTB, nftables, MACsec, IPsec (ESP), several routing tables, PPP |
| LuCI's own Wireless page for all of this | It shows and edits the settings; which of its fields the script honours is in `wifi.md` |

## Trying it without a unit

All in the LuCI lab's virtual router (`src/tools/lucilab/run.sh` first), all passing on 2026-12-27:

- `src/tools/netlab/run.sh`, 27 checks. It adds a bridge with two VLANs, a routed network, and a VXLAN
  tunnel with its bridge (with the very options `fx-gateway` writes, and the route for its frame size), puts
  one Wi-Fi network on each through this port's handler, reads where netifd put every interface, compares
  `fx-wifi-open`'s own reading, and puts the router's settings back.
- `src/tools/netlab/gateway.sh`, 20 checks. What `fx-gateway preview` writes for a made-up
  `gateway.conf`: the tunnel sections, the tunnel names it must refuse, the Wi-Fi lines and their options,
  and that a second look over its own result changes nothing.
- `src/tools/wifilab/run.sh`, 92 checks: the hostapd files, among them twelve Wi-Fi networks on twelve
  kinds of network (`nets` case).

In `netlab` the radio is a stand-in (`stub-fx-wifi-open`): no hostapd runs there.
