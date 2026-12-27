#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# netlab/run.sh: where does OpenWrt's netifd put a Wi-Fi network of each kind, with this port's Wi-Fi handler?
# In the LuCI lab's virtual router (../lucilab/run.sh must be up): real netifd, the real handler
# (lib/netifd/wireless/fxopen.sh), dummy interfaces in place of a radio. It changes that router's network
# settings for the test and puts them back. Run in WSL from anywhere.
W=$(cd "$(dirname "$0")/../../.." && pwd)
S="ssh -q -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8 -o PreferredAuthentications=none -p 2223 root@127.0.0.1"
$S 'rm -rf /tmp/netlab; mkdir -p /tmp/netlab' || { echo "the lab router does not answer"; exit 1; }
tr -d '\r' < $W/src/files/lib/netifd/wireless/fxopen.sh | $S 'cat > /tmp/netlab/fxopen.sh'
tr -d '\r' < $W/src/files/usr/sbin/fx-wifi-open | $S 'cat > /tmp/netlab/fx-wifi-open; chmod 755 /tmp/netlab/fx-wifi-open'
tr -d '\r' < $W/src/tools/netlab/stub-fx-wifi-open | $S 'cat > /tmp/netlab/stub'
tr -d '\r' < $W/src/tools/netlab/inside.sh | $S 'cat > /tmp/netlab/inside.sh'
# the tool that reads a bridge port's VLANs, if the router lacks it (a package of OpenWrt's own),
# and OpenWrt's own VXLAN settings support, for the tunnel case; without it that case is skipped
$S 'command -v bridge >/dev/null && [ -f /lib/netifd/proto/vxlan.sh ] && [ -x /usr/libexec/ip-full ] || { opkg update >/dev/null 2>&1; opkg install ip-bridge ip-full vxlan >/dev/null 2>&1; }; command -v bridge >/dev/null || echo "note: no bridge tool could be installed"'
# detached from this connection: the test restarts the router's network, which can cut it
$S 'start-stop-daemon -S -b -m -p /tmp/netlab/pid -x /bin/sh -- -c "sh /tmp/netlab/inside.sh > /tmp/netlab/out 2>&1; echo \$? > /tmp/netlab/rc"'
for i in $(seq 1 40); do sleep 3; $S 'test -f /tmp/netlab/rc' 2>/dev/null && break; done
$S 'cat /tmp/netlab/out; echo "exit $(cat /tmp/netlab/rc 2>/dev/null)"; echo "lab as before: wireless file $(ls /etc/config/wireless 2>/dev/null | wc -l), test devices $(ls /sys/class/net | grep -c "fxa\|fxd\|br-t\|tvx")"'
