# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# timelab: /lib/fx/time.sh and the sysntpd hook on a plain OpenWrt 23.05.4 (x86, KVM), with a stand-in receiver.
# Needs: qemu-system-x86_64 with KVM, gcc, ssh, patch; base.img in the work folder, from
#   https://downloads.openwrt.org/releases/23.05.4/targets/x86/64/openwrt-23.05.4-x86-64-generic-ext4-combined.img.gz
# The VM reaches the internet through QEMU's own user networking; SSH to it is on 127.0.0.1:2222. About 40 minutes.
W=${W:-$(cd "$(dirname "$0")/../../.." && pwd)}   # the top of this repository
L=${L:-$HOME/timelab}; mkdir -p $L; cd $L   # work folder: base.img (the unpacked image) goes here
LOG=$L/timelab.log; : > $LOG
say(){ echo "$(date +%H:%M:%S) $*" | tee -a $LOG; }
pkill -f "timelab/vm.img" 2>/dev/null; sleep 1
cp base.img vm.img
gcc -O2 -static -o fakegps $W/src/tools/timelab/fakegps.c || exit 1
qemu-system-x86_64 -enable-kvm -m 256 -smp 2 -display none -daemonize -pidfile vm.pid \
 -drive file=$L/vm.img,format=raw,if=virtio \
 -netdev user,id=n0,net=192.168.1.0/24,host=192.168.1.2,dhcpstart=192.168.1.50,hostfwd=tcp:127.0.0.1:2222-192.168.1.1:22 -device virtio-net-pci,netdev=n0 \
 -netdev user,id=n1 -device virtio-net-pci,netdev=n1 -serial file:$L/serial.log
trap 'kill $(cat $L/vm.pid) 2>/dev/null' EXIT
S="ssh -q -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 -o PreferredAuthentications=none -p 2222 root@127.0.0.1"
g(){ $S "$@" </dev/null 2>&1; }
put(){ $S "cat > $2 && chmod ${3:-644} $2" < $1; }
for i in $(seq 60); do g true && break; sleep 2; done
g true || { say "FAIL the virtual router did not come up"; exit 1; }
say "up: $(g 'grep DISTRIB_DESCRIPTION /etc/openwrt_release')"
for i in $(seq 30); do g 'ping -c1 -W2 downloads.openwrt.org >/dev/null' && break; sleep 2; done
g 'opkg update >/dev/null 2>&1; opkg install chrony 2>&1 | tail -2'
g '/etc/init.d/chronyd stop; /etc/init.d/chronyd disable; rm -f /etc/hotplug.d/iface/20-chrony; mkdir -p /lib/fx; cp /etc/init.d/sysntpd /root/sysntpd.stock'
g 'cat /etc/init.d/sysntpd' > stock.sysntpd
tr -d '\r' < $W/src/files/lib/fx/time.sh > t.sh; put t.sh /lib/fx/time.sh
cp stock.sysntpd t.sh; patch -s t.sh < $W/src/patches-openwrt/sysntpd-gps-candidate.patch && put t.sh /etc/init.d/sysntpd 755 || { say "FAIL the hook patch does not apply to this image's sysntpd"; exit 1; }
tr -d '\r' < $W/src/files/usr/sbin/fx-gps > t.sh; put t.sh /usr/sbin/fx-gps 755
put fakegps /usr/sbin/fakegps 755
printf '#!/bin/sh\n# stand-in for the receiver tool: fx-loc feed SOCKET FILE\n[ "$1" = feed ] && exec /usr/sbin/fakegps "$2" /etc/fakegps.offset\n' > t.sh; put t.sh /usr/sbin/fx-loc 755
g 'echo 0 > /etc/fakegps.offset'
g 'uci set system.ntp.enable_server=1; uci commit system'   # as on the router; a plain image has it off
g '/etc/init.d/sysntpd stop; chronyd -q "server 0.openwrt.pool.ntp.org iburst" >/dev/null 2>&1; echo "clock set once from the internet: $(date -u +%H:%M:%S)"' | tee -a $LOG
C="chronyc -h /var/run/fx-time/chronyd.sock -n"
ok(){ if [ "$1" = 0 ]; then say "PASS $2"; else say "FAIL $2 :: $3"; fi; }
servers(){ g "uci -q delete system.ntp.server; for s in $*; do uci add_list system.ntp.server=\$s; done; uci commit system; /etc/init.d/sysntpd restart; sleep 3"; }
gps_state(){ g "$C -c sources" | awk -F, '$3=="GPS"{print $2}'; }
picked(){ g "$C -c sources" | awk -F, '$2=="*"{print $3}'; }
gps_is(){ [ "$(gps_state)" = "$1" ]; }
on_server(){ local p=$(picked); [ -n "$p" ] && [ "$p" != GPS ]; }
feeder(){ g 'cat /tmp/fakegps.state' | cut -d' ' -f1; }
waitfor(){ local n=$1; shift; for i in $(seq $n); do "$@" && return 0; sleep 10; done; return 1; }
mark(){ g "logger -t lab MARK$1"; }
moved(){ g "logread | sed -n '/MARK$1/,\$p' | grep -c 'System clock wrong'"; }   # corrections over 0.5 s since the mark
off(){ g "$C -c tracking" | cut -d, -f5; }
small(){ awk -v o="$1" 'BEGIN{ if (o<0) o=-o; exit !(o < 0.1) }'; }
P1="0.openwrt.pool.ntp.org 1.openwrt.pool.ntp.org 2.openwrt.pool.ntp.org"

# 1. nothing listed: as stock
servers $P1
p=$(g 'ps w | grep -E "[n]tpd|[c]hronyd|[f]akegps"')
echo "$p" | grep -q "/usr/sbin/ntpd -n" && ! echo "$p" | grep -q chronyd; ok $? "1. without gps in the list: ntpd runs as always, no chronyd" "$p"

if [ -z "$QUICK" ]; then   # QUICK=1: only the start, the fallbacks and the way back
# 2. gps first, receiver right
servers gps $P1
p=$(g 'ps w | grep -E "[n]tpd|[c]hronyd|[f]akegps"')
echo "$p" | grep -q "chronyd -n -u chrony" && echo "$p" | grep -q fakegps && ! echo "$p" | grep -q "/usr/sbin/ntpd"; ok $? "2a. gps first: chronyd (as its own user) and the listener run, ntpd does not" "$p"
waitfor 18 gps_is '*'; ok $? "2b. the clock follows GPS" "$(g "$C sources")"
g "$C sources" | tee -a $LOG
g 'netstat -lun | grep -q ":123 "'; ok $? "2c. time is served on port 123"
r=$(g 'ntpd -d -n -q -w -p 127.0.0.1 2>&1 | grep -m1 -E "reply|offset"'); [ -n "$r" ]; ok $? "2d. a client gets an answer: $r"
waitfor 6 g 'test -e /var/state/dnsmasqsec'; ok $? "2e. what waits for a right clock was told (dnsmasqsec)"
say "   fx-gps look: $(g '/usr/sbin/fx-gps look' | tr -d '\n' | cut -c1-330)"
g 'logread | grep fx-time | tail -1' | tee -a $LOG

# 3. the receiver jumps one second while the clock follows it
mark 3; g 'echo 1000 > /etc/fakegps.offset'; sleep 5
[ "$(feeder)" = held ]; ok $? "3a. a reading 1 s from the clock is held back at once ($(g 'cat /tmp/fakegps.state'))"
sleep 200; o=$(off); small "$o" && [ "$(moved 3)" = 0 ]; ok $? "3b. 200 s into the hold the clock has not moved ($o s, corrections: $(moved 3))"
waitfor 30 gps_is 'x'; ok $? "3c. after the hold the readings pass, and the daemon leaves the receiver out" "$(g "$C sources")"
g "$C sources" | tee -a $LOG
on_server; ok $? "3d. the clock follows a server then: $(picked)"
sleep 40; o=$(off); small "$o" && [ "$(moved 3)" = 0 ]; ok $? "3e. the clock never went with it ($o s, corrections: $(moved 3))" "$(g 'logread | grep chronyd | tail -5')"

# 4. right again
g 'echo 0 > /etc/fakegps.offset'
waitfor 30 gps_is '*'; ok $? "4. right again: the clock follows GPS again" "$(g "$C sources")"

# 5. silent for five minutes, then back
g 'echo silent > /etc/fakegps.offset'; say "   receiver silent from now"
waitfor 36 on_server; ok $? "5a. silent receiver: a server takes over ($(picked))" "$(g "$C sources")"
sleep 300; g "$C sources" | tee -a $LOG
on_server; ok $? "5b. after five more silent minutes still on a server: $(picked)"
g 'echo 0 > /etc/fakegps.offset'
waitfor 30 gps_is '*'; ok $? "5c. receiver back: the clock follows GPS again" "$(g "$C sources")"

# 6. a fresh start with the receiver 0.8 s wrong: where the daemon alone let the clock be moved
g 'echo 800 > /etc/fakegps.offset'; mark 6; g '/etc/init.d/sysntpd restart'; sleep 8
[ "$(feeder)" = held ]; ok $? "6a. fresh start, receiver 0.8 s wrong: held back ($(g 'cat /tmp/fakegps.state'))"
sleep 240; o=$(off); small "$o" && [ "$(moved 6)" = 0 ]; ok $? "6b. four minutes in, the clock has not moved ($o s, corrections: $(moved 6))" "$(g 'logread | grep chronyd | tail -5')"
waitfor 30 gps_is 'x'; ok $? "6c. after the hold the receiver is left out" "$(g "$C sources")"
sleep 30; o=$(off); small "$o" && [ "$(moved 6)" = 0 ]; ok $? "6d. the clock never went with it ($o s, corrections: $(moved 6))" "$(g 'logread | grep chronyd | tail -5')"
g 'echo 0 > /etc/fakegps.offset'

# 7. the listener dies
a=$(g 'pidof fakegps'); g 'kill $(pidof fakegps)'; sleep 15; b=$(g 'pidof fakegps'); [ -n "$b" ] && [ "$a" != "$b" ]; ok $? "7. a listener that dies is started again ($a -> $b)"

# 8. gps last: a server is preferred
servers $P1 gps
g 'grep -E "^server|^refclock" /var/etc/fx-chrony.conf' | tee -a $LOG
waitfor 30 on_server; ok $? "8. gps last: the first server is followed ($(picked)), GPS rated '$(gps_state)'" "$(g "$C sources")"
g "$C sources" | tee -a $LOG

# 9. no internet servers at all and a clock 5 s wrong: only the receiver can set it
g '/etc/init.d/sysntpd stop; date -s "@$(( $(date +%s) + 5 ))" >/dev/null; echo -5000 > /etc/fakegps.offset'
d0=$(( $(g 'date +%s') - $(date +%s) )); mark 9
servers gps
sleep 60; d1=$(( $(g 'date +%s') - $(date +%s) )); [ "$(feeder)" = held ] && [ $d1 -ge 4 ]; ok $? "9a. gps alone, clock $d0 s wrong: readings held at first, clock still $d1 s wrong ($(g 'cat /tmp/fakegps.state'))"
waitfor 36 sh -c "d=\$(( \$($S 'date +%s' </dev/null) - \$(date +%s) )); [ \$d -le 1 ] && [ \$d -ge -1 ]"; d2=$(( $(g 'date +%s') - $(date +%s) )); ok $? "9b. nothing else corrected the clock in five minutes, so the receiver set it: now $d2 s from this machine's" "$(g "$C sources"; g 'logread | grep chronyd | tail -4')"
g 'logread | sed -n "/MARK9/,\$p" | grep -E "System clock wrong|Selected|stepped" | tail -3' | tee -a $LOG
g 'echo 0 > /etc/fakegps.offset'

# 10. not serving
servers gps $P1
g 'uci set system.ntp.enable_server=0; uci commit system; /etc/init.d/sysntpd restart; sleep 4'
g 'netstat -lun | grep -q ":123 "'; [ $? != 0 ]; ok $? "10. with Provide NTP server off, port 123 is closed"
g 'uci set system.ntp.enable_server=1; uci commit system'

else
servers gps $P1; sleep 20; g 'ps w | grep -E "[c]hrony"' | cut -c1-150 | tee -a $LOG
e=$(g 'tr "\0" " " < /proc/$(pidof fakegps)/environ'); echo "$e" | grep -q FXLOC_NMEA_UDP; [ $? = 1 ]; ok $? "13a. no NMEA port set: the listener is not told of one"
g 'uci set system.ntp.gps_nmea_port=10110; uci commit system; /etc/init.d/sysntpd restart'; sleep 6
e=$(g 'tr "\0" " " < /proc/$(pidof fakegps)/environ'); echo "$e" | grep -q "FXLOC_NMEA_UDP=10110"; ok $? "13b. gps_nmea_port set: the listener is started with it" "$e"
g 'uci set system.ntp.gps_nmea_port="10110; reboot"; uci commit system; /etc/init.d/sysntpd restart'; sleep 6
e=$(g 'tr "\0" " " < /proc/$(pidof fakegps)/environ'); echo "$e" | grep -q FXLOC_NMEA_UDP; [ $? = 1 ]; ok $? "13c. a port that is not a number is not passed on" "$e"
g 'uci -q delete system.ntp.gps_nmea_port; uci commit system'
g '/etc/init.d/chronyd enable; /etc/init.d/chronyd start'; sleep 3
say "   the package's own service started beside ours: $(g 'ps w | grep -c "/usr/sbin/[c]hronyd"') chronyd daemons"
g '/etc/init.d/sysntpd restart'; sleep 5
p=$(g 'ps w | grep "/usr/sbin/[c]hronyd"'); en=$(g '/etc/init.d/chronyd enabled && echo on || echo off')
[ "$(echo "$p" | grep -c chronyd)" = 1 ] && echo "$p" | grep -q "fx-chrony.conf" && [ "$en" = off ]; ok $? "14. the package's own chronyd service, switched on again, is stopped and switched off: one daemon, ours" "$en :: $p"
fi
# 11. gps listed, chronyd missing
g 'mv /usr/sbin/chronyd /usr/sbin/chronyd.off; /etc/init.d/sysntpd restart; sleep 4'
p=$(g 'ps w | grep -E "[n]tpd|[c]hronyd|[f]akegps"')
echo "$p" | grep -q "/usr/sbin/ntpd -n" && ! echo "$p" | grep -q -- "-p gps" && ! echo "$p" | grep -q fakegps; ok $? "11. gps listed but no chronyd: ntpd runs with the servers, never told of gps" "$p"
g 'logread | grep fx-time | tail -1' | tee -a $LOG
g 'mv /usr/sbin/chronyd.off /usr/sbin/chronyd'

# 12. gps taken out again
servers gps $P1; sleep 15   # chronyd again first, so this is the way back from it
servers $P1
p=$(g 'ps w | grep -E "[n]tpd|[c]hrony|[f]akegps"')
say "   3 s after the change: $(echo "$p" | cut -c1-120 | tr '\n' ';')"
sleep 12; p=$(g 'ps w | grep -E "[n]tpd|[c]hrony|[f]akegps"')
echo "$p" | grep -q "/usr/sbin/ntpd -n" && ! echo "$p" | grep -q -E "chrony|fakegps"; ok $? "12. gps taken out: ntpd again; chronyd, the listener and the waiting helper gone" "$p"
g 'logread | grep -E "ntpd|procd" | tail -4' | cut -c1-160 | tee -a $LOG
say "done: $(grep -c ' PASS ' $LOG) passed, $(grep -c ' FAIL ' $LOG) failed"
