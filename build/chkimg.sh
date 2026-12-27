# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
W=${W:-$(cd "$(dirname "$0")/.." && pwd)}
# Check a built root against the source files: every file under owrt/files/usr/sbin and etc/hotplug.d is in the image, identical and executable.
R=$HOME/fx4200/owrt-root; F=$W/owrt/files; bad=0
for f in $(cd $F && find usr/sbin etc/hotplug.d etc/init.d -type f); do
	sudo cmp -s $R/$f $F/$f || { echo "DIFFERS: $f"; bad=1; }
	sudo test -x $R/$f || { echo "NOT EXECUTABLE: $f"; bad=1; }
done
K=$(ls $R/lib/modules | grep "^5\.15\.[0-9]" | head -1); sudo ls -la $R/lib/modules/$K/vxlan.ko | cut -c1-60; sudo cat $R/etc/modules.d/50-vxlan
sudo ls $R/etc/fx/ | tr '\n' ' '; echo; sudo test -e $R/etc/fx/gateway.conf && { echo "SITE SETTINGS IN IMAGE"; bad=1; }
sudo test -d $R/etc/fx/wifi-keys && { echo "WIFI KEYS IN IMAGE"; bad=1; }
# every file and folder that came from owrt/files belongs to root (a key file owned by a build user once locked SSH out)
n=$(cd $F && find . -mindepth 1 | while IFS= read -r p; do o=$(sudo stat -c %u:%g "$R/$p" 2>/dev/null); [ -z "$o" ] || [ "$o" = 0:0 ] || echo "$p"; done | wc -l)   # a path the build moved elsewhere is not counted
[ "$n" = 0 ] || { echo "NOT ROOT'S: $n paths from owrt/files"; bad=1; }
# chronyd is there for GPS as a time candidate, but never starts by itself
sudo test -x $R/usr/sbin/chronyd || { echo "NO chronyd"; bad=1; }
ls $R/etc/rc.d | grep -q chronyd && { echo "chronyd WOULD START BY ITSELF"; bad=1; }
sudo test -e $R/etc/hotplug.d/iface/20-chrony && { echo "chrony's interface hook is in"; bad=1; }
sudo grep -q fx_time_start $R/etc/init.d/sysntpd || { echo "sysntpd WITHOUT the time hook"; bad=1; }
sudo grep -q "^chrony:" $R/etc/passwd || echo "note: no chrony user in the image (chronyd would run as root)"
# the pages and the keepers of 2026-12-26: there, root's, and the services start by themselves
for f in $(cd $F && ls www/luci-static/resources/view/fx/*.js www/luci-static/resources/view/status/include/12_cellular.js usr/share/rpcd/acl.d/luci-app-fx*.json usr/share/luci/menu.d/luci-app-fx*.json); do   # every page of the port, its menu entries and what it may run
	sudo cmp -s $R/$f $F/$f || { echo "DIFFERS: $f"; bad=1; }
done
for l in S95fx-usage K05fx-usage S12fx-queues S97fx-signal K05fx-signal; do sudo test -L $R/etc/rc.d/$l || { echo "NOT ENABLED: $l"; bad=1; }; done
sudo test -L $R/sbin/tc && sudo test -x $R/usr/libexec/tc-tiny || {   # /sbin/tc is a link with an absolute target
 echo "NO tc (fx-queues would do nothing)"; bad=1; }
sudo test -e $R/etc/fx/usage && { echo "A USAGE COUNT IN THE IMAGE"; bad=1; }
sudo test -e $R/etc/fx/signal-hours && { echo "A SIGNAL HISTORY IN THE IMAGE"; bad=1; }
sudo test -e $R/etc/fx/trial-armed && { echo "THE RECORDER IS ARMED IN THE IMAGE"; bad=1; }
# commands a script calls that this image does not have: OpenWrt's BusyBox is smaller than a desktop's (no pkill, no
# timeout), and a call to what is not there fails quietly at the worst moment. Looked for where a command stands.
for c in pkill timeout arping curl strings od paste killall5 seq tac nproc realpath stdbuf; do
	for d in bin sbin usr/bin usr/sbin; do sudo test -e $R/$d/$c && continue 2; done
	( cd $F && grep -rnIE "(^|[;&|({]|\\$\\(|\\b(then|do|else|if|while|until|exec|xargs)[[:space:]])[[:space:]]*$c([[:space:]]|\$)" usr/sbin etc/init.d etc/hotplug.d etc/uci-defaults lib sbin 2>/dev/null |
		grep -vE "^[^:]*:[0-9]*:[[:space:]]*#" ) > /tmp/chkimg.miss
	[ -s /tmp/chkimg.miss ] && { echo "CALLS $c, WHICH THE IMAGE DOES NOT HAVE:"; cut -c1-160 /tmp/chkimg.miss; bad=1; }
done
rm -f /tmp/chkimg.miss
# the openssl command the support file seals with, in its own folder, and the stock libcrypto untouched beside it
sudo test -x $R/opt/ossl/usr/bin/openssl && sudo test -f $R/opt/ossl/usr/lib/libcrypto.so.3 || { echo "NO OPENSSL IN /opt/ossl"; bad=1; }
sudo cmp -s $R/opt/ossl/usr/lib/libcrypto.so.3 $R/usr/lib/libcrypto.so.3 && { echo "/usr/lib/libcrypto.so.3 IS OPENWRT'S: the stock one was replaced"; bad=1; }
[ $bad = 0 ] && echo "image check: pass"
