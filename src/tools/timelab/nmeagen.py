#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
"""Checks what nmeagen printed: every sentence's checksum, length and field count, and that the figures read back
from the sentences are the ones that went in (named in each case's title)."""
import re, sys
from functools import reduce

FIELDS = {'GGA': 15, 'RMC': 13, 'GSA': 19}
bad = 0
def fail(msg):
    global bad; bad += 1; print('FAIL', msg)
def angle(v, hemi):
    if not v: return None
    dot = v.index('.'); deg = float(v[:dot - 2]); minutes = float(v[dot - 2:])
    if not 0 <= minutes < 60: fail('minutes %s' % v)
    d = deg + minutes / 60
    return -d if hemi in 'SW' else d

cases = re.split(r'^== ', sys.stdin.read(), flags=re.M)[1:]
for case in cases:
    title, _, body = case.partition('\n')
    want = dict(kv.split('=') for kv in title.split() if '=' in kv)
    lines = [l for l in body.split('\n') if l.startswith('$')]
    made = int(re.search(r'-- made (\d+)', body).group(1))
    if made != len(lines): fail('%s: said %d, printed %d' % (title, made, len(lines)))
    if body.count('\r\n') < len(lines): fail(title + ': a sentence without CR LF')
    got = {}; sats = {}; used = {}
    for l in lines:
        l = l.rstrip('\r')
        if len(l) + 2 > 82: fail('%s: %d characters: %s' % (title, len(l) + 2, l))
        m = re.fullmatch(r'\$([A-Z]{2})([A-Z]{3}),(.*)\*([0-9A-F]{2})', l)
        if not m: fail(title + ': not a sentence: ' + l); continue
        if reduce(lambda a, c: a ^ ord(c), l[1:l.index('*')], 0) != int(m.group(4), 16): fail(title + ': checksum: ' + l)
        talker, kind, f = m.group(1), m.group(2), m.group(3).split(',')
        if kind in FIELDS and len(f) + 1 != FIELDS[kind]: fail('%s: %s has %d fields: %s' % (title, kind, len(f) + 1, l))
        if kind == 'GGA':
            got['lat'] = angle(f[1], f[2] or 'N'); got['lon'] = angle(f[3], f[4] or 'E'); got['q'] = f[5]; got['alt'] = f[8]; got['time'] = f[0]
            if f[9] != 'M' or f[11] != 'M': fail(title + ': GGA units: ' + l)
        elif kind == 'RMC':
            got['valid'] = f[1]; got['knots'] = f[6]; got['course'] = f[7]; got['date'] = f[8]
            if (got['lat'], got['lon']) != (angle(f[2], f[3] or 'N'), angle(f[4], f[5] or 'E')): fail(title + ': RMC and GGA differ')
        elif kind == 'GSA':
            ids = [x for x in f[2:14] if x]
            if len(set(ids)) != len(ids): fail(title + ': a satellite twice in GSA: ' + l)
            used[f[17]] = ids
            if f[1] == '1' and (ids and 'nofix' not in title): fail(title + ': GSA says no fix: ' + l)
        elif kind == 'GSV':
            if len(f) < 3 or (len(f) - 3) % 4: fail(title + ': GSV fields: ' + l); continue
            s = sats.setdefault(talker, {'total': int(f[0]), 'seen': [], 'inview': int(f[2]), 'ids': []})
            s['seen'].append(int(f[1]))
            for i in range(3, len(f), 4):
                sid, el, az, snr = f[i:i + 4]
                s['ids'].append(int(sid))
                if el and not 0 <= int(el) <= 90: fail(title + ': elevation ' + el)
                if az and not 0 <= int(az) <= 359: fail(title + ': azimuth ' + az)
                if snr and not 1 <= int(snr) <= 99: fail(title + ': signal ' + snr)
                if az and not el: fail(title + ': azimuth without elevation')
        else: fail(title + ': a kind not expected: ' + l)
    for t, s in sats.items():
        if s['seen'] != list(range(1, s['total'] + 1)): fail('%s: %sGSV numbered %s of %d' % (title, t, s['seen'], s['total']))
        if len(s['ids']) != s['inview'] or len(set(s['ids'])) != len(s['ids']): fail('%s: %sGSV lists %d, says %d' % (title, t, len(s['ids']), s['inview']))
        top = {'GP': 64, 'GL': 96, 'GA': 36, 'GB': 63, 'GI': 14}[t]; low = 65 if t == 'GL' else 1
        if any(not (low <= i <= top or (t == 'GP' and 193 <= i <= 202)) for i in s['ids']): fail('%s: %sGSV numbers out of range: %s' % (title, t, s['ids']))
    nofix = title.startswith('nofix')
    if nofix:
        if got.get('q') != '0' or got.get('valid') != 'V' or got.get('lat') is not None: fail(title + ': a position went out without a fix')
    else:
        if got.get('q') != '1' or got.get('valid') != 'A': fail(title + ': the fix is not marked')
        for k in ('lat', 'lon'):
            if abs(got[k] - float(want[k])) > 2e-6: fail('%s: %s read back %r' % (title, k, got[k]))
        for k in ('alt', 'knots', 'course'):
            if k in want and got.get(k) != want[k]: fail('%s: %s read back %r' % (title, k, got.get(k)))
    if 'notime' in title:
        if got.get('time') or got.get('date'): fail(title + ': a time went out')
    elif not re.fullmatch(r'\d{6}\.\d\d', got.get('time', '')) or not re.fullmatch(r'\d{6}', got.get('date', '')): fail(title + ': time or date')
    if 'sats' in want and sum(s['inview'] for s in sats.values()) != int(want['sats']): fail('%s: %d satellites in GSV' % (title, sum(s['inview'] for s in sats.values())))
    if title.startswith('fix lat=10.5 lon=-20.25 alt=123.4 knots'):
        if used != {'1': ['02', '05', '08', '11', '46', '194'], '2': ['65', '69'], '3': ['02', '09'], '4': ['15']}: fail(title + ': satellites in use: %r' % used)
        if sorted(sats) != ['GA', 'GB', 'GL', 'GP']: fail(title + ': talkers %r' % sorted(sats))
        if got['time'] != '090205.25' or got['date'] != '261226': fail(title + ': time %s date %s' % (got['time'], got['date']))
    print('PASS' if not bad else '....', title, '(%d sentences)' % len(lines))
print('all pass' if not bad else 'FAILED: %d' % bad)
sys.exit(1 if bad else 0)
