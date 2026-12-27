# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# Runs inside the lab's virtual router (netlab/run.sh). Real netifd, this port's real Wi-Fi handler, dummy
# interfaces for the Wi-Fi networks: where does netifd put a Wi-Fi network of each kind, and does
# fx-wifi-open's own reading of the settings agree with what netifd says?
T=/tmp/netlab; bad=0
say() { [ "$1" = ok ] || bad=$((bad+1)); echo "$([ "$1" = ok ] && echo "ok   " || echo "FAIL ") $2"; }
t() { [ "$2" = "$3" ] && say ok "$1" || say no "$1 (got '$2', wanted '$3')"; }
[ -e /etc/config/wireless ] && { echo "the lab has a wireless file: stop"; exit 9; }
cp /etc/config/network $T/network.before
undo() {
	wifi down >/dev/null 2>&1; sleep 1
	cp $T/network.before /etc/config/network; rm -f /etc/config/wireless /lib/netifd/wireless/fxopen.sh /usr/sbin/fx-wifi-open
	[ -f $T/had-real ] || true
	ip link del fxd0 2>/dev/null
	/etc/init.d/network restart >/dev/null 2>&1; sleep 6
	for i in fxa0 fxa1 fxa2 fxa3 fxa4 fxa5; do ip link del $i 2>/dev/null; done
}
trap undo EXIT
mkdir -p /lib/netifd/wireless; cp $T/fxopen.sh /lib/netifd/wireless/fxopen.sh; chmod 755 /lib/netifd/wireless/fxopen.sh
cp $T/stub /usr/sbin/fx-wifi-open; chmod 755 /usr/sbin/fx-wifi-open
ip link set eth1 up 2>/dev/null
ip link add fxd0 type dummy 2>/dev/null || ip link add link eth1 name fxd0 type vlan id 100; ip link set fxd0 up   # a wired port for the test bridge
cat >> /etc/config/network <<E

config device 'tbr'
	option name 'br-t'
	option type 'bridge'
	list ports 'fxd0'
config bridge-vlan
	option device 'br-t'
	option vlan '10'
	list ports 'fxd0:u*'
config bridge-vlan
	option device 'br-t'
	option vlan '20'
	list ports 'fxd0:t'
config interface 'tv10'
	option device 'br-t.10'
	option proto 'static'
	option ipaddr '192.168.110.1'
	option netmask '255.255.255.0'
config interface 'tv20'
	option device 'br-t.20'
	option proto 'static'
	option ipaddr '192.168.120.1'
	option netmask '255.255.255.0'
config interface 'trouted'
	option proto 'static'
	option ipaddr '192.168.150.1'
	option netmask '255.255.255.0'
E
# a VXLAN tunnel by OpenWrt's own settings (its "vxlan" package), a bridge on it, and a network on that bridge:
# the very options fx-gateway writes for a tunnel (to one far end, nothing learned, 1500 bytes inside, not bound
# to a port), and the route that lets its packets leave whole
VX=0; [ -f /lib/netifd/proto/vxlan.sh ] && VX=1
[ $VX = 1 ] && cat >> /etc/config/network <<E
config interface 'tvx'
	option proto 'vxlan'
	option peeraddr '192.168.1.250'
	option ipaddr '192.168.1.1'
	option vid '77'
	option port '4789'
	option learning '0'
	option mtu '1500'
config route 'tvxr'
	option interface 'lan'
	option target '192.168.1.250/32'
	option mtu '1600'
config device 'tvxbr'
	option name 'br-tvx'
	option type 'bridge'
	list ports 'tvx'
config interface 'tvxnet'
	option device 'br-tvx'
	option proto 'none'
E
cat > /etc/config/wireless <<E
config wifi-device 'radio0'
	option type 'fxopen'
	option channel '6'
config wifi-iface 'w0'
	option device 'radio0'
	option mode 'ap'
	option ifname 'fxa0'
	option network 'lan'
	option ssid 'on the LAN bridge'
config wifi-iface 'w1'
	option device 'radio0'
	option mode 'ap'
	option ifname 'fxa1'
	option network 'tv20'
	option ssid 'on VLAN 20'
config wifi-iface 'w2'
	option device 'radio0'
	option mode 'ap'
	option ifname 'fxa2'
	option network 'tv10'
	option ssid 'on VLAN 10'
config wifi-iface 'w3'
	option device 'radio0'
	option mode 'ap'
	option ifname 'fxa3'
	option network 'trouted'
	option ssid 'routed'
config wifi-iface 'w4'
	option device 'radio0'
	option mode 'ap'
	option ifname 'fxa4'
	option network 'made'
	option ssid 'on a network that is not there'
E
[ $VX = 1 ] && cat >> /etc/config/wireless <<E
config wifi-iface 'w5'
	option device 'radio0'
	option mode 'ap'
	option ifname 'fxa5'
	option network 'tvxnet'
	option ssid 'on a VXLAN tunnel'
E
/etc/init.d/network restart >/dev/null 2>&1
i=0; while [ $i -lt 40 ]; do sleep 1; i=$((i+1)); [ "$(ubus call network.wireless status 2>/dev/null | jsonfilter -e '@.radio0.up')" = true ] && break; done
sleep 4
t "netifd runs the radio through this port's handler" "$(ubus call network.wireless status | jsonfilter -e '@.radio0.up')" "true"
t "netifd knows every Wi-Fi interface" "$(ubus call network.wireless status | jsonfilter -e '@.radio0.interfaces[*].ifname' | sort | tr '\n' ' ')" "fxa0 fxa1 fxa2 fxa3 fxa4 $([ $VX = 1 ] && echo 'fxa5 ')"
echo "     what netifd told the handler: $(cat /var/run/fx-wifi/radio0.bridges | tr '\n' ';')"
t "netifd's bridge for each network" "$(cat /var/run/fx-wifi/radio0.bridges | tr '\n' ';')" "fxa0 br-lan;fxa1 br-t;fxa2 br-t;$([ $VX = 1 ] && echo 'fxa5 br-tvx;')"
m() { basename "$(readlink /sys/class/net/$1/master 2>/dev/null)" 2>/dev/null; }
t "LAN: netifd put the interface into br-lan" "$(m fxa0)" "br-lan"
t "VLAN 20: netifd put the interface into the bridge" "$(m fxa1)" "br-t"
t "VLAN 10: the same bridge" "$(m fxa2)" "br-t"
if command -v bridge >/dev/null; then
	v() { bridge vlan show dev $1 | sed -n '2,$p;1{/^port/!p}' | awk '{ for (i = 1; i <= NF; i++) if ($i ~ /^[0-9]+$/) { n = $i; f = ""; for (j = i + 1; j <= NF; j++) f = f " " $j; printf "%s%s;", n, f } }'; }
	t "VLAN 20: the port carries VLAN 20 only, untagged" "$(v fxa1)" "20 PVID Egress Untagged;"
	t "VLAN 10: the port carries VLAN 10 only, untagged" "$(v fxa2)" "10 PVID Egress Untagged;"
	t "the wired port: 10 untagged, 20 tagged" "$(v fxd0)" "10 PVID Egress Untagged;20;"
else say no "no 'bridge' tool on the virtual router: the VLAN of each port is not read"; fi
t "the bridge filters VLANs" "$(cat /sys/class/net/br-t/bridge/vlan_filtering)" "1"
t "routed: no bridge" "$(m fxa3)" ""
t "routed: the Wi-Fi interface is that network's device" "$(ifstatus trouted | jsonfilter -e '@.device')/$(ifstatus trouted | jsonfilter -e '@.up')" "fxa3/true"
t "routed: the network's address is on the Wi-Fi interface" "$(ip -4 addr show dev fxa3 | grep -c 'inet 192.168.150.1/24')" "1"
t "a network that is not there: netifd leaves the interface alone" "$(m fxa4)" ""
if [ $VX = 1 ]; then
	t "VXLAN: netifd made the tunnel device" "$(grep -c '^DEVTYPE=vxlan$' /sys/class/net/tvx/uevent 2>/dev/null)" "1"
	t "VXLAN: frames for everyone go to the far end set" "$(bridge fdb show dev tvx 2>/dev/null | grep -c '^00:00:00:00:00:00 dst 192.168.1.250 ')" "1"
	t "VXLAN: the tunnel is a port of its bridge" "$(m tvx)" "br-tvx"
	t "VXLAN: netifd put the Wi-Fi interface into the tunnel's bridge" "$(m fxa5)" "br-tvx"
	t "VXLAN: 1500 bytes inside, tunnel and bridge" "$(cat /sys/class/net/tvx/mtu)/$(cat /sys/class/net/br-tvx/mtu)" "1500/1500"
	if ip -d link show tvx 2>/dev/null | grep -q vxlan; then
		t "VXLAN: number 77, from the address set, nothing learned" "$(ip -d link show tvx | grep -c 'vxlan id 77 .*local 192.168.1.1 .*nolearning')" "1"
		t "VXLAN: packets to the far end may be 1600 bytes" "$(ip route get 192.168.1.250 | grep -c 'mtu 1600')" "1"
	else echo "SKIP  the tunnel's own details: no full 'ip' tool on this router"; fi
	t "fx-wifi-open's reading of 'tvxnet'" "$($T/fx-wifi-open net tvxnet)" "br-tvx"
else echo "SKIP  VXLAN by OpenWrt's own settings: the 'vxlan' package is not on this router"; fi
# the real script's own reading of the same settings (it is what "check", "conf" without netifd and the tests use)
X=$T/fx-wifi-open
for p in "lan|br-lan" "tv20|br-t 20" "tv10|br-t 10" "trouted|" "made|"; do
	t "fx-wifi-open's reading of '${p%%|*}'" "$($X net ${p%%|*})" "${p#*|}"
done
# netifd's switch on the bridge ports of Wi-Fi interfaces (stock behaviour, for the record)
echo "     bridge port multicast_to_unicast as netifd left it: $(for i in fxa0 fxa1; do printf '%s=%s ' $i $(cat /sys/class/net/$i/brport/multicast_to_unicast 2>/dev/null); done)"
echo "netlab: $([ $bad = 0 ] && echo "all passed" || echo "$bad FAILED")"
exit $bad
