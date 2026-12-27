# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# lucilab: the port's LuCI pages in a real LuCI. A plain OpenWrt 23.05.4 (x86, KVM, the image of the time lab) gets the
# page, menu and access files as they are, the port's own shell tools as they are (fx-usage, fx-signal, fx-gps), and
# stand-ins for the tools that need the modem, which answer with made-up figures (fixtures/*.json). The web page is
# then at http://127.0.0.1:8088 on this machine; root has no password there, so keep it on this machine.
# Needs qemu-system-x86 with KVM, ssh and curl, and the time lab's unpacked image (see ../timelab/run.sh).
# "run.sh stop" ends the virtual router. After a change to a page: push.sh. For texts with markup in them: push.sh hostile.
W=${W:-$(cd "$(dirname "$0")/../../.." && pwd)}   # the top of this repository
L=${L:-$HOME/lucilab}; mkdir -p $L; cd $L || exit 1
BASE=${BASE:-$HOME/timelab/base.img}             # the unpacked OpenWrt 23.05.4 x86 image
pkill -f "lucilab/vm.img" 2>/dev/null; sleep 1
[ "$1" = stop ] && { echo stopped; exit 0; }
cp "$BASE" vm.img || { echo "no image at $BASE"; exit 1; }
qemu-system-x86_64 -enable-kvm -m 256 -smp 2 -display none -daemonize -pidfile vm.pid \
 -drive file=$L/vm.img,format=raw,if=virtio \
 -netdev user,id=n0,net=192.168.1.0/24,host=192.168.1.2,dhcpstart=192.168.1.50,hostfwd=tcp:127.0.0.1:2223-192.168.1.1:22,hostfwd=tcp:127.0.0.1:8088-192.168.1.1:80 -device virtio-net-pci,netdev=n0 \
 -netdev user,id=n1 -device virtio-net-pci,netdev=n1 -serial file:$L/serial.log
S="ssh -q -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 -o PreferredAuthentications=none -p 2223 root@127.0.0.1"
g(){ $S "$@" </dev/null 2>&1; }
for i in $(seq 60); do g true && break; sleep 2; done
g true || { echo "FAIL the virtual router did not come up"; exit 1; }
echo "up: $(g 'grep DISTRIB_DESCRIPTION /etc/openwrt_release'); LuCI: $(g 'ls /www/luci-static/resources/luci.js 2>&1')"
F=$W/src/files
tar -C $F --owner=0 --group=0 -cf - www/luci-static/resources/view/fx www/luci-static/resources/view/status/include/12_cellular.js usr/share/luci/menu.d usr/share/rpcd/acl.d \
	usr/sbin/fx-usage usr/sbin/fx-signal usr/sbin/fx-gps usr/sbin/fx-report usr/sbin/fx-pagestamp | $S 'tar -C / -xf - && chmod 755 /usr/sbin/fx-usage /usr/sbin/fx-signal /usr/sbin/fx-gps /usr/sbin/fx-report /usr/sbin/fx-pagestamp && mkdir -p /etc/fxlab /etc/fx'
tar -C $W/src/tools/lucilab/fixtures --owner=0 --group=0 -cf - radio.json modem.json gps.json sms.json control-look.json control-radio.json | $S 'tar -C /etc/fxlab -xf -'
$S 'sh -s' <<'LAB'
cat > /usr/sbin/fx-radio <<'X'
#!/bin/sh
# lab stand-in for the modem's signal tool: made-up answers, the first carrier's figures moving with the clock
case "$1" in
json) awk -v t=$(date +%s) 'BEGIN { p = -84 + sin(t / 400) * 5; s = 28 + cos(t / 250) * 6 }
	{ sub(/"rsrp":-?[0-9.]+/, "\"rsrp\":" sprintf("%.1f", p)); sub(/"sinr":-?[0-9.]+/, "\"sinr\":" sprintf("%.1f", s)); print }' /etc/fxlab/radio.json;;
modem) cat /etc/fxlab/modem.json;;
identity) echo '{"imei":"000000000000000"}';;
*) exit 1;;
esac
X
cat > /usr/sbin/fx-control <<'X'
#!/bin/sh
# lab stand-in for the connection tool
case "$1" in
look) cat /etc/fxlab/control-look.json;;
radio) cat /etc/fxlab/control-radio.json;;
history) printf '%s\n' "2026-12-26 02:31:40 start: the modem is up after 21 s" "2026-12-26 02:32:02 connected with IPv4 and IPv6" "2026-12-26 02:32:20 internet works over cellular: yes (IPv4 and IPv6 tested)";;
*) echo "this is a lab: nothing to do for $1";;
esac
X
cat > /usr/sbin/fx-sms <<'X'
#!/bin/sh
# lab stand-in for the message tool
case "$1" in
show) cat /etc/fxlab/sms.json;;
send) echo '{"sent":false,"why":"this is a lab without a modem"}'; exit 1;;
*) exit 1;;
esac
X
cat > /usr/sbin/fxlab-gps <<'X'
#!/bin/sh
# lab stand-in for the listener: keeps the status file as a listener that feeds the time daemon would
while :; do
	n=$(uci -q get system.ntp.gps_nmea_port); t=$(date +%s)
	sed -e 's/"listening":false/"listening":true,"feeding":true/' -e "s/\"stamp\":[0-9]*/\"stamp\":$t/" -e 's/"fix":false/"fix":true/' \
		${n:+-e "s/^{/{\"nmea_port\":$n,\"nmea_from\":\"router\",\"nmea_out\":$((t % 100000)),/"} /etc/fxlab/gps.json > /var/run/fx-gps.json.new && mv /var/run/fx-gps.json.new /var/run/fx-gps.json
	sleep 2
done
X
# the data count: the real tool, counting this virtual router's own second network card
mv /usr/sbin/fx-usage /usr/sbin/fx-usage.real
printf '#!/bin/sh\nFXUSAGE_DEV=eth1 exec /usr/sbin/fx-usage.real "$@"\n' > /usr/sbin/fx-usage
chmod 755 /usr/sbin/fx-radio /usr/sbin/fx-control /usr/sbin/fx-sms /usr/sbin/fxlab-gps /usr/sbin/fx-usage
# made-up past: 40 days of data, a day of signal minutes, a month of signal hours
awk 'BEGIN { now = systime(); for (i = 40; i >= 1; i--) { if (i == 9) continue; t = now - i * 86400
	printf "%s %.0f %.0f\n", strftime("%Y-%m-%d", t), (2.2 + sin(i) * 1.6 + (i % 7 == 0 ? 6 : 0)) * 1e9, (0.25 + cos(i) * 0.1) * 1e9 } }' > /etc/fx/usage
printf 'CYCLE=17\nLIMIT=100\n' > /etc/fx/usage.conf
mkdir -p /var/run/fx-signal
awk 'BEGIN { now = systime(); for (i = 1439; i >= 1; i--) { t = now - i * 60; h = strftime("%Y-%m-%d-%H", t)
	if (i > 600 && i < 640) continue
	if (i > 300 && i < 306) { printf "%d %s - - - - - - 0\n", t, h; continue }
	low = (i > 900 && i < 960)
	printf "%d %s 5G %s %s %.1f -10.7 %.1f %d\n", t, h, (low ? "n71" : "n41"), (low ? "15.0" : "100.0"), -84 + sin(i / 40) * 5 - (low ? 14 : 0), 28 + cos(i / 25) * 6 - (low ? 12 : 0), (low ? 0 : 2) } }' > /var/run/fx-signal/log
awk 'BEGIN { now = systime(); for (i = 700; i >= 1; i--) { t = now - i * 3600; h = strftime("%Y-%m-%d-%H", t)
	if (i > 300 && i < 330) continue
	if (i == 100) { printf "%s 0 60 - - - - - - -\n", h; continue }
	p = -86 + sin(i / 9) * 6; s = 22 + cos(i / 7) * 8
	printf "%s %d %d %.1f %.1f %.1f %.1f %.1f %.1f %s\n", h, (i == 50 ? 31 : 60), (i == 50 ? 4 : 0), p, p - 4, p + 3, s, s - 6, s + 4, (i % 40 < 3 ? "n71" : "n41") } }' > /etc/fx/signal-hours
start-stop-daemon -S -b -x /usr/sbin/fxlab-gps
start-stop-daemon -S -b -x /usr/sbin/fx-signal -- run
FXUSAGE_DEV=eth1 start-stop-daemon -S -b -x /usr/sbin/fx-usage.real -- run
rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache; /etc/init.d/rpcd restart; sleep 2
for c in "fx-control look" "fx-radio json" "fx-usage show" "fx-signal show 180" "fx-signal show hours" "fx-gps look" "fx-sms show"; do
	printf '%s: ' "$c"; /usr/sbin/$c | jsonfilter -e '@' >/dev/null 2>&1 && echo "answers with JSON ($(/usr/sbin/$c | wc -c) bytes)" || echo "NO JSON"
done
LAB
# The band tool is the real one, built for this machine against the made-up modem of ../bandlab/fakeq.h, which is
# on the network only while 5G band 41 is allowed; its seconds are a fifth of a second long. The support file's
# password needs the openssl command, which the plain image lacks: it is fetched from the release's own feed.
if gcc -O2 -static -Wall -Wextra -include $W/src/tools/bandlab/fakeq.h -DTICK_MS=200 -o $L/fx-band-lab $W/src/tools/fxband.c; then
	$S 'cat > /usr/sbin/fx-band.bin && chmod 755 /usr/sbin/fx-band.bin' < $L/fx-band-lab
	$S 'sh -s' <<'LAB'
cat > /usr/sbin/fx-band <<'X'
#!/bin/sh
# lab stand-in: the real band tool against a made-up modem
cd /etc/fxlab && FAKE_NEED_NR=41 FAKE_GAP=4 exec /usr/sbin/fx-band.bin "$@"
X
cat > /usr/sbin/fx-band-after <<'X'
#!/bin/sh
# lab stand-in for the router's side of a band change: the connection was up, and the internet works three
# seconds after the network is back, unless /etc/fxlab/nodata exists
case "$1" in before) exit 0;; check) sleep 3; [ -e /etc/fxlab/nodata ] && { echo "pings pass but the download failed"; exit 1; }; exit 0;; back) exit 0;; esac
X
chmod 755 /usr/sbin/fx-band-after
chmod 755 /usr/sbin/fx-band; echo "fx-band show: $(fx-band show | cut -c1-60)"
LAB
else echo "no band tool in the lab: it did not build here (a C compiler with a static C library is needed)"; fi
# the real speed tool, measuring over the loopback device against this machine's own web server
tr -d '\r' < $F/usr/sbin/fx-speed | $S 'cat > /usr/sbin/fx-speed.real && chmod 755 /usr/sbin/fx-speed.real'
$S 'sh -s' <<'LAB'
cat > /usr/sbin/fx-speed <<'X'
#!/bin/sh
FXSPEED_IF=loopback FXSPEED_CONF=/etc/fxlab/speed.conf FXSPEED_KEEP=/etc/fxlab/speed-history exec /bin/sh /usr/sbin/fx-speed.real "$@"
X
chmod 755 /usr/sbin/fx-speed
printf 'DOWN_URL=http://127.0.0.1/speed.bin\nUP_URL=http://127.0.0.1/cgi-bin/fxup\nSTREAMS=3\n' > /etc/fxlab/speed.conf
[ -s /www/speed.bin ] || dd if=/dev/zero of=/www/speed.bin bs=1M count=24 2>/dev/null
printf '#!/bin/sh\ncat > /dev/null\nprintf "Content-Type: text/plain\\n\\nok\\n"\n' > /www/cgi-bin/fxup; chmod 755 /www/cgi-bin/fxup
echo "fx-speed show: $(fx-speed show | cut -c1-60)"
LAB
$S 'command -v openssl >/dev/null || { opkg update >/dev/null 2>&1; opkg install openssl-util >/dev/null 2>&1; }; command -v openssl >/dev/null && echo "openssl: there" || echo "openssl: NOT there (no password on the support file in this lab)"; rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache; /etc/init.d/rpcd reload' </dev/null
echo "web: $(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:8088/cgi-bin/luci/) at http://127.0.0.1:8088"
