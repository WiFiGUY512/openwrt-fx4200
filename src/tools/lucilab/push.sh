# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# push.sh: put the page files into the running LuCI lab again (after a change), and with "hostile" make the stand-in
# tools answer with markup where a real unit has text from outside: a message, its sender, the network's name, a
# band, a verdict, a history line. A page that shows any of it as anything but text has a fault. "plain" undoes it.
W=${W:-$(cd "$(dirname "$0")/../../.." && pwd)}   # the top of this repository
S="ssh -q -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 -o PreferredAuthentications=none -p 2223 root@127.0.0.1"
tar -C $W/src/files --owner=0 --group=0 -cf - www/luci-static/resources/view/fx www/luci-static/resources/view/status/include/12_cellular.js usr/share/luci/menu.d usr/share/rpcd/acl.d usr/sbin/fx-gps usr/sbin/fx-report | $S 'tar -C / -xf - && chmod 755 /usr/sbin/fx-gps /usr/sbin/fx-report'
tar -C $W/src/tools/lucilab/fixtures --owner=0 --group=0 -cf - radio.json modem.json gps.json sms.json control-look.json control-radio.json | $S 'tar -C /etc/fxlab -xf -'
if [ "$1" = hostile ]; then
	T=$(mktemp -d)
	python3 - "$W/src/tools/lucilab/fixtures" "$T" <<'PY'
import json, sys
src, dst = sys.argv[1], sys.argv[2]
H = '<img src=x onerror="document.title=1337"><b>B</b>'
def walk(o, keys):
    if isinstance(o, dict):
        for k, v in o.items():
            if k in keys and isinstance(v, str): o[k] = H
            else: walk(v, keys)
    elif isinstance(o, list):
        for v in o: walk(v, keys)
for name, keys in [('radio', ['name', 'band', 'tech']), ('modem', ['model', 'firmware']), ('sms', ['from', 'to', 'text']), ('control-look', ['says', 'connection']),
                   ('control-radio', ['carrier', 'data_path']), ('gps', ['time_from', 'sys'])]:
    o = json.load(open('%s/%s.json' % (src, name), encoding='utf-8')); walk(o, keys)
    json.dump(o, open('%s/%s.json' % (dst, name), 'w', encoding='utf-8'), separators=(',', ':'))
PY
	tar -C $T --owner=0 --group=0 -cf - . | $S 'tar -C /etc/fxlab -xf -'; rm -rf $T
	$S "sed -i 's#internet works over cellular: yes#<img src=x onerror=document.title=1337> yes#' /usr/sbin/fx-control"
	$S 'cd /etc/fxlab; for f in radio modem sms control-look control-radio gps; do jsonfilter -i $f.json -e "@" >/dev/null 2>&1 && echo "$f: JSON with markup in its texts" || echo "$f: BROKEN"; done'
fi
$S 'rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache; /etc/init.d/rpcd reload; ls /www/luci-static/resources/view/fx/ | tr "\n" " "'
