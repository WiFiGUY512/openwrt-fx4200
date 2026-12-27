# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# gpsdtest.sh: do the sentences fxnmea.h makes mean to gpsd what was put in? Starts gpsd on a UDP port of this machine,
# sends it nmeagen's first case once a second, and reads gpsd's own JSON back. Needs gpsd and gpspipe (apt: gpsd gpsd-clients).
cd "$(dirname "$0")" || exit 1
command -v gpsd >/dev/null && command -v gpspipe >/dev/null || { echo "gpsd or gpspipe is not installed"; exit 2; }
gcc -O1 -I.. -o /tmp/nmeagen nmeagen.c -lm || exit 1
/tmp/nmeagen | awk '/^== /{c++} c==1 && /^\$/' > /tmp/gpsd-burst.txt
pkill -f "gpsd -N.*udp://127.0.0.1:10111" 2>/dev/null
gpsd -N -n -G -S 2948 udp://127.0.0.1:10111 > /tmp/gpsd.log 2>&1 & G=$!
sleep 1
python3 - <<'PY' &
import socket, time
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
lines = open('/tmp/gpsd-burst.txt', 'rb').read().split(b'\n')
for n in range(8):
    for l in lines:
        if l: s.sendto(l.rstrip(b'\r') + b'\r\n', ('127.0.0.1', 10111))
    time.sleep(1)
PY
timeout 9 gpspipe -w 127.0.0.1:2948 > /tmp/gpsd.json 2>/dev/null
kill $G 2>/dev/null; wait 2>/dev/null
python3 - <<'PY'
import json
tpv = sky = None
for l in open('/tmp/gpsd.json'):
    try: o = json.loads(l)
    except ValueError: continue
    if o.get('class') == 'TPV' and 'lat' in o: tpv = o
    if o.get('class') == 'SKY' and o.get('satellites'): sky = o
bad = 0
def ok(name, got, want):
    global bad
    good = got == want if not isinstance(want, float) else got is not None and abs(got - want) < 1e-5
    print(('PASS ' if good else 'FAIL ') + name + ': ' + repr(got) + ('' if good else ', wanted ' + repr(want))); bad += not good
if not tpv: print('FAIL gpsd gave no position'); bad += 1
else:
    ok('latitude', tpv.get('lat'), 10.5); ok('longitude', tpv.get('lon'), -20.25); ok('mode (3 = with height)', tpv.get('mode'), 3)
    ok('height above sea level', round(tpv.get('altMSL', tpv.get('alt', 0)), 1), 123.4); ok('time', tpv.get('time'), '2026-12-26T09:02:05.250Z')
    ok('speed m/s', round(tpv.get('speed', -1), 2), 0.51)
if not sky: print('FAIL gpsd gave no satellites'); bad += 1
else:
    sats = sky['satellites']; used = sorted((s.get('gnssid'), s.get('svid')) for s in sats if s.get('used'))
    ok('satellites listed', len(sats), 27); ok('satellites in use', len(used), 11)
    ok('systems heard (gpsd: 0 GPS, 1 SBAS, 2 Galileo, 3 BeiDou, 5 QZSS, 6 GLONASS)', sorted(set(s.get('gnssid') for s in sats)), [0, 1, 2, 3, 5, 6])
    ok('in use, by gpsd system and number', used, [(0, 2), (0, 5), (0, 8), (0, 11), (1, 133), (2, 2), (2, 9), (3, 15), (5, 2), (6, 1), (6, 5)])
    ok('hdop', sky.get('hdop'), 1.0)
print('gpsd', open('/tmp/gpsd.log').read()[:0], 'all pass' if not bad else 'FAILED: %d' % bad)
PY
gpsd -V 2>&1 | head -1
