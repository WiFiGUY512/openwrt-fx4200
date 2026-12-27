#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# wifilab/run.sh: try fx-wifi-open's settings-to-hostapd part without a radio.
#  1. In the LuCI lab's virtual router (real OpenWrt, real uci; ../lucilab/run.sh must be up): "check" and "conf" on
#     made-up settings files, with FX_CONF / FX_RUN pointing at folders under /tmp/fxw.
#  2. Here: the hostapd files it wrote are read by the very hostapd build the unit runs (OpenWrt 24.10's wpad,
#     build/owrt-wpad24, under qemu-user): a line it does not know or a wrong value shows as "Line N: ...".
#     hostapd then stops because there is no radio, which is the expected end.
# Run as root in WSL from anywhere. Prints one line per check and "all passed" or the count that failed.
W=$(cd "$(dirname "$0")/../../.." && pwd); ROOT=${FX_ROOT23:-$HOME/fx4200/owrt-root}	# an unpacked OpenWrt 23.05 root for 64-bit ARM (compose.sh leaves one there)
S="ssh -q -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 -o PreferredAuthentications=none -p 2223 root@127.0.0.1"
OLD=${1:-}	# a former fx-wifi-open to compare with (its hostapd files for the plain settings must not differ)
$S 'rm -rf /tmp/fxw; mkdir -p /tmp/fxw'
tr -d '\r' < $W/src/files/usr/sbin/fx-wifi-open | $S 'cat > /tmp/fxw/fx-wifi-open; chmod 755 /tmp/fxw/fx-wifi-open'
[ -n "$OLD" ] && tr -d '\r' < "$OLD" | $S 'cat > /tmp/fxw/fx-wifi-open.old; chmod 755 /tmp/fxw/fx-wifi-open.old'
tr -d '\r' < $W/src/tools/wifilab/cases.sh | $S 'cat > /tmp/fxw/cases.sh'
$S 'sh /tmp/fxw/cases.sh' ; rc=$?
# the files back, to the same place, so the paths inside them (address lists, key holder files) hold here too
rm -rf /tmp/fxw; mkdir -p /tmp/fxw; $S 'tar -C /tmp -cf - fxw' | tar -C /tmp -xf -
Q=$(command -v qemu-aarch64-static); H=${FX_WPAD24:-$W/build/owrt-wpad24}	# the hostapd build, unpacked or as wpad24.tgz
# the build as it is packed for the unit (wpad24pack.sh): unpacked beside the test files
[ -x $H/wpad ] || { [ -f $H/wpad24.tgz ] && mkdir -p /tmp/fxw/wpad && tar -C /tmp/fxw/wpad -xzf $H/wpad24.tgz && H=$(dirname $(find /tmp/fxw/wpad -name wpad -type f | head -1)); }
if [ -z "$Q" ] || [ ! -x $H/wpad ] || [ ! -e $ROOT/lib/ld-musl-aarch64.so.1 ]; then echo "SKIP  hostapd's own reading of the files (qemu-aarch64-static, build/owrt-wpad24 or the 23.05 root tree is missing)"; exit $rc; fi
hread() { $Q $ROOT/lib/ld-musl-aarch64.so.1 --library-path $H/lib:$ROOT/lib:$ROOT/usr/lib --argv0 hostapd $H/wpad "$1" 2>&1; }
bad=0; n=0
for f in /tmp/fxw/[a-z]*/run/radio*.conf; do
	n=$((n+1)); o=$(hread $f)
	if echo "$o" | grep -q "^Line [0-9]\|errors found in configuration"; then bad=$((bad+1)); echo "FAIL  hostapd reads ${f#/tmp/fxw/}: $(echo "$o" | grep "^Line [0-9]\|errors found" | head -3 | tr '\n' ' ')"; fi
done
echo "$([ $bad = 0 ] && echo "ok   " || echo "FAIL ") hostapd $(hread -v 2>&1 | head -1 | cut -d' ' -f2) read $n files written by the script, $bad with a fault"
# and the reader does catch a fault: the same file with one wrong line
f=$(ls /tmp/fxw/*/run/radio*.conf | head -1); cp $f /tmp/fxw/wrong.conf; echo "no_such_item=1" >> /tmp/fxw/wrong.conf
hread /tmp/fxw/wrong.conf | grep -q "^Line [0-9]" && echo "ok    hostapd names a wrong line when there is one" || { echo "FAIL  hostapd did not name a wrong line: the reading above proves nothing"; bad=$((bad+1)); }
[ $rc = 0 ] && [ $bad = 0 ] && echo "all passed" || echo "FAILED (settings checks $rc, hostapd reading $bad)"
