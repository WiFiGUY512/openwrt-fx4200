#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# netlab/gateway.sh: what fx-gateway would write, without applying anything. In the LuCI lab's virtual router
# (../lucilab/run.sh must be up) it puts a made-up /etc/fx/gateway.conf and wireless file, runs "fx-gateway preview"
# (which works on a copy of the settings) and reads the copy: the tunnels as OpenWrt's vxlan settings, tunnel names
# that must be refused, the Wi-Fi lines and their options, and that a second look over its own result changes
# nothing. Then the router is as before. Run in WSL from anywhere.
W=$(cd "$(dirname "$0")/../../.." && pwd)
S="ssh -q -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 -o PreferredAuthentications=none -p 2223 root@127.0.0.1"
$S 'rm -rf /tmp/gwt; mkdir -p /tmp/gwt'
tr -d '\r' < $W/src/files/usr/sbin/fx-gateway | $S 'cat > /tmp/gwt/fx-gateway; chmod 755 /tmp/gwt/fx-gateway'
tr -d '\r' < $W/src/files/usr/sbin/fx-wifi-open | $S 'cat > /tmp/gwt/fx-wifi-open; chmod 755 /tmp/gwt/fx-wifi-open'
$S 'sh -s' <<'L'
[ -e /etc/config/wireless ] && { echo "the lab has a wireless file: stop"; exit 1; }
[ -e /etc/fx/gateway.conf ] && { echo "the lab has a gateway.conf: stop"; exit 1; }
mkdir -p /etc/fx/wifi-keys; echo "lab-iot-password" > /etc/fx/wifi-keys/things; echo "lab-core-password" > /etc/fx/wifi-keys/home
cat > /etc/fx/gateway.conf <<'E'
UPLINK=eth1
ADDR=10.0.0.2
MASK=255.255.255.252
PEER=10.0.0.1
INSIDE="192.168.50.0/24"
TUNNELS="10:things 20:home 30:core 40:lan x:bad 50:Bad-Name 60:muchtoolonganame"
VTEP="10.0.0.9"
TUNFRAME=1600
WIFI="things|2g|Lab IoT|multicast_to_unicast=1 isolate=1
home|2g|Lab Core
home|5g|Lab Core|encryption=sae-mixed ieee80211w=1 hostapd_bss_options+=ap_max_inactivity=600 hostapd_bss_options+=wmm_enabled=1 ssid=Evil network=lan Bad-Name=1 justaword maxassoc="
E
cat > /etc/config/wireless <<'E'
config wifi-device 'radio0'
	option type 'mac80211'
	option band '2g'
	option channel '6'
config wifi-device 'radio1'
	option type 'mac80211'
	option band '5g'
	option channel '149'
	option htmode 'HT40'
config wifi-iface 'default_radio0'
	option device 'radio0'
	option mode 'ap'
	option network 'lan'
	option ssid 'Lab Net'
	option encryption 'psk2+ccmp'
	option key 'lab-password-1'
config wifi-iface 'default_radio1'
	option device 'radio1'
	option mode 'ap'
	option network 'lan'
	option ssid 'Lab Net'
	option encryption 'psk2+ccmp'
	option key 'lab-password-1'
E
/tmp/gwt/fx-gateway preview 2>&1 | sed -n '/== Wi-Fi networks/,/== not shown/p' | grep -v "key" | cut -c1-90
P=/tmp/fx-gateway-preview
g() { uci -c $P -q get wireless.$1 2>/dev/null; }
t() { [ "$2" = "$3" ] && echo "ok   $1" || echo "FAIL $1: got '$2', wanted '$3'"; }
t "line 1: the option it names" "$(g fxw1.multicast_to_unicast)/$(g fxw1.isolate)" "1/1"
t "line 2: no fourth field, nothing added" "$(g fxw2.multicast_to_unicast)/$(g fxw2.encryption)" "/psk2+ccmp"
t "line 3: none it did not name" "$(g fxw3.multicast_to_unicast)" ""
t "line 3: encryption replaced" "$(g fxw3.encryption)/$(g fxw3.ieee80211w)" "sae-mixed/1"
t "line 3: a list of two" "$(g fxw3.hostapd_bss_options)" "ap_max_inactivity=600 wmm_enabled=1"
t "line 3: the line's own fields stay" "$(g fxw3.ssid)/$(g fxw3.network)" "Lab Core/home"
n() { uci -c $P -q get network.$1 2>/dev/null; }
t "tunnel 10: OpenWrt's vxlan interface" "$(n vx10)/$(n vx10.proto)/$(n vx10.peeraddr)/$(n vx10.ipaddr)/$(n vx10.vid)/$(n vx10.port)/$(n vx10.learning)/$(n vx10.mtu)/$(n vx10.tunlink)" "interface/vxlan/10.0.0.9/10.0.0.2/10/4789/0/1500/"
t "tunnel 10: its bridge" "$(n fxb10)/$(n fxb10.name)/$(n fxb10.type)/$(n fxb10.ports)" "device/br-things/bridge/vx10"
t "tunnel 10: its network" "$(n things)/$(n things.device)/$(n things.proto)" "interface/br-things/none"
t "tunnel 20: the same" "$(n vx20.vid)/$(n fxb20.name)/$(n fxb20.ports)/$(n home.device)" "20/br-home/vx20/br-home"
t "a tunnel named as the uplink network is left out" "$(n vx30)$(n fxb30)/$(n core.device)" "/eth1"
t "a tunnel named as a network that is there is left out" "$(n vx40)$(n fxb40)/$(n lan.device)" "/br-lan"
t "bad numbers and names are left out" "$(n vxx)$(n vx50)$(n vx60)" ""
t "the route that lets tunnel packets leave whole" "$(n fxrv.target)/$(n fxrv.mtu)/$(n fxrv.interface)" "10.0.0.9/32/1600/core"
t "the Wi-Fi script's reading of the result" "$(FX_CONF=$P /tmp/gwt/fx-wifi-open net things)/$(FX_CONF=$P /tmp/gwt/fx-wifi-open net home)" "br-things/br-home"
/tmp/gwt/fx-gateway show 2>&1 | grep -i "tunnel" | sed 's/^/  show: /'
t "line 3: a bad name and a bare word are left out" "$(uci -c $P show wireless.fxw3 | grep -ci 'bad\|justaword')" "0"
t "line 3: name= leaves no option" "$(g fxw3.maxassoc)" ""
/tmp/gwt/fx-gateway preview 2>&1 >/dev/null | sed 's/^/  said: /' 
FX_CONF=$P /tmp/gwt/fx-wifi-open check; echo "check on them: exit $?"
FX_CONF=$P FX_RUN=/tmp/gwt/run /tmp/gwt/fx-wifi-open conf >/dev/null 2>&1
for r in radio0 radio1; do awk -v r=$r '/^(interface|bss)=/{n=$0} /^multicast_to_unicast=/{print r " " n ": " $0}' /tmp/gwt/run/$r.conf; done
t "hostapd's bridge lines" "$(grep -h '^bridge=' /tmp/gwt/run/radio0.conf /tmp/gwt/run/radio1.conf | tr '\n' ' ')" "bridge=br-lan bridge=br-things bridge=br-home bridge=br-lan bridge=br-home "
cat /tmp/gwt/run/radio0.ports /tmp/gwt/run/radio1.ports | tr '\n' ';'; echo
first=$(uci -c $P show wireless | grep "ifname" | sort | tr '\n' ' ')
cp /etc/config/network /tmp/gwt/network.before; cp $P/wireless /etc/config/wireless; cp $P/network /etc/config/network; /tmp/gwt/fx-gateway preview >/dev/null 2>&1
t "second look: a tunnel's bridge keeps one port, its name is still its own" "$(n fxb10.ports)/$(n things.device)" "vx10/br-things"
cp /tmp/gwt/network.before /etc/config/network
second=$(uci -c $P show wireless | grep "ifname" | sort | tr '\n' ' ')
t "second look: the list is not doubled" "$(g fxw3.hostapd_bss_options)" "ap_max_inactivity=600 wmm_enabled=1"
[ "$first" = "$second" ] && echo "looked at again over its own result: every interface name stays ($(echo $first | wc -w) names)" || { echo "NAMES MOVE: $first"; echo "        -> $second"; }
echo "names unique: $(uci -c $P show wireless | sed -n "s/.*ifname='\(.*\)'/\1/p" | sort | uniq -d | wc -l) doubled"
echo "the system's own settings as left by this test: wireless sections $(uci show wireless | grep -c '=wifi-iface') (5 after the second look)"
echo "network settings as before the test: $(cmp -s /tmp/gwt/network.before /etc/config/network && echo yes || echo NO)"
rm -rf /etc/config/wireless /etc/fx/gateway.conf /etc/fx/wifi-keys/things /etc/fx/wifi-keys/home /tmp/gwt /tmp/fx-gateway-preview; rmdir /etc/fx/wifi-keys 2>/dev/null
L
