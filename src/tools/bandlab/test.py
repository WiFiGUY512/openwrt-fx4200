#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# test.py HOSTBINARY: the band tool against the made-up modem of fakeq.h. Each case runs in its own empty folder.
# The binary is built with  -include bandlab/fakeq.h -DTICK_MS=5 -DETC_DIR='"etc"' -DRUN_DIR='"run"'
import json, os, signal, struct, subprocess, sys, tempfile, time

BIN = os.path.abspath(sys.argv[1])
CAN_LTE = [1, 2, 3, 4, 5, 7, 8, 12, 13, 14, 17, 18, 19, 20, 25, 26, 29, 30, 38, 39, 40, 41, 42, 43, 46, 48, 66, 70, 71]
CAN_NR = [2, 5, 7, 12, 13, 14, 25, 26, 30, 38, 41, 48, 66, 70, 71, 77, 78]
NOW_LTE = [2, 4, 5, 7, 12, 13, 14, 17, 25, 26, 29, 30, 38, 41, 42, 43, 46, 48, 66, 70, 71]
NOW_NR = [2, 5, 7, 12, 13, 14, 25, 26, 29, 30, 38, 41, 48, 66, 70, 71, 77, 78]
fails = 0

def check(name, ok, detail=''):
    global fails
    if not ok:
        fails += 1
        print('FAIL', name, detail)

def run(d, args, env=None, timeout=60):
    e = dict(os.environ); e.update(env or {})
    r = subprocess.run([BIN] + args, cwd=d, env=e, capture_output=True, text=True, timeout=timeout)
    return r.returncode, r.stdout.strip(), r.stderr.strip()

def show(d, env=None):
    rc, out, err = run(d, ['show'], env)
    return json.loads(out)

def log(d):
    try: return open(os.path.join(d, 'modem', 'log')).read().splitlines()
    except FileNotFoundError: return []

def lst(a): return ','.join(str(x) for x in a)

def words(bands, n):
    w = [0] * n
    for b in bands: w[(b - 1) // 64] |= 1 << ((b - 1) % 64)
    return w

def fresh(): return tempfile.mkdtemp(prefix='bandlab-')

# 1. the bytes of a request, against this file's own packing of what libqmi's description says
for keep, lte, nr, nsa in [(0, [2, 66], [41, 71], None), (1, [1, 64, 65, 256], [1, 512], [77]), (0, None, [41], [41, 78]), (1, [71], None, None)]:
    args = ['encode'] + (['keep'] if keep else [])
    want = b''
    if lte is not None: args.append('lte=' + lst(lte)); want += struct.pack('<BH4Q', 0x24, 32, *words(lte, 4))
    if nr is not None: args.append('nr=' + lst(nr)); want += struct.pack('<BH8Q', 0x2F, 64, *words(nr, 8))
    if nsa is not None: args.append('nsa=' + lst(nsa)); want += struct.pack('<BH8Q', 0x30, 64, *words(nsa, 8))
    want += struct.pack('<BHB', 0x17, 1, keep)
    rc, out, err = run(fresh(), args)
    check('encode %s' % args, rc == 0 and out == want.hex(), out)
# "encode" sends what it is given: nsa is not made to follow nr there (that is "set"'s doing)

# 2. an answer's bytes into lists
ans = struct.pack('<BH4B', 0x02, 4, 0, 0, 0, 0) + struct.pack('<BHH', 0x11, 2, 0x50) + struct.pack('<BH4Q', 0x23, 32, *words([2, 66, 71, 256], 4)) \
    + struct.pack('<BH8Q', 0x2C, 64, *words([41, 77, 512], 8)) + struct.pack('<BH8Q', 0x2D, 64, *words([5], 8))
rc, out, err = run(fresh(), ['decode', ans.hex()])
j = json.loads(out)
check('decode', j['lte'] == [2, 66, 71, 256] and j['nr'] == [41, 77, 512] and j['nsa'] == [5] and j['modes'] == 0x50 and j['told'] == {'lte': True, 'nr': True, 'nsa': True}, out)
rc, out, err = run(fresh(), ['decode', (struct.pack('<BH4B', 0x02, 4, 0, 0, 0, 0) + struct.pack('<BH', 0x23, 32) + b'\x02').hex()])   # cut short
check('decode cut short', rc == 0 and json.loads(out)['told']['lte'] is False, out)

# 3. show
d = fresh(); s = show(d)
check('show', s['can'] == {'lte': CAN_LTE, 'nr': CAN_NR} and s['now'] == {'lte': NOW_LTE, 'nr': NOW_NR, 'nsa': NOW_NR} and s['modes'] == ['lte', '5g'] and s['registered'] is True and 'first' not in s and 'job' not in s, s)
rc, out, err = run(d, ['text']); check('text', rc == 0 and '4G bands allowed:  2, 4, 5' in out and 'Registered on a network: yes' in out, out)

# 4. a change that comes through: tried, not kept
d = fresh(); env = {'FAKE_NEED_NR': '41', 'FAKE_GAP': '3'}
rc, out, err = run(d, ['set', 'lte=2,66', 'nr=n41,n71'], env); j = json.loads(out)
check('set rc', rc == 0 and j['state'] == 'done' and j['result'] == 'set', out)
check('set says', 'Allowed now: 4G 2, 66; 5G 41, 71.' in j['says'] and 'holds until the modem restarts' in j['says'] and 'again after' in j['says'], j['says'])
check('set log', log(d) == ['set lte=2,66 nr=41,71 nsa=41,71 dur=0 err=0'], log(d))
check('set first kept', open(d + '/etc/bands-first').read().strip() == 'lte=%s nr=%s nsa=%s' % (lst(NOW_LTE), lst(NOW_NR), lst(NOW_NR)))
check('set not stored', not os.path.exists(d + '/modem/perm'))
s = show(d, env); check('set show', s['now'] == {'lte': [2, 66], 'nr': [41, 71], 'nsa': [41, 71]} and s['first']['lte'] == NOW_LTE and s['job']['result'] == 'set', s)
# the same again: nothing sent
rc, out, err = run(d, ['set', 'lte=2,66', 'nr=41,71'], env); check('same', rc == 0 and json.loads(out)['result'] == 'same' and len(log(d)) == 1, out)
# back to what was found; the file is not written again
first = open(d + '/etc/bands-first').read()
rc, out, err = run(d, ['set', 'first'], env); check('first', rc == 0 and show(d, env)['now'] == {'lte': NOW_LTE, 'nr': NOW_NR, 'nsa': NOW_NR} and open(d + '/etc/bands-first').read() == first, out)
# a band of the found list may be asked for again, though the modem does not name it among those it can use
rc, out, err = run(d, ['set', 'nr=41'], env); rc, out, err = run(d, ['set', 'nr=29,41'], env); check('found band', rc == 0 and show(d, env)['now']['nr'] == [29, 41], out)
# everything the modem can use
rc, out, err = run(d, ['set', 'all'], env); s = show(d, env); check('all', rc == 0 and s['now'] == {'lte': CAN_LTE, 'nr': CAN_NR, 'nsa': CAN_NR}, s['now'])
# one kind only: the others are not sent
n = len(log(d)); rc, out, err = run(d, ['set', 'lte=66'], env); check('lte only', rc == 0 and log(d)[n:] == ['set lte=66 dur=0 err=0'], log(d)[n:])
n = len(log(d)); rc, out, err = run(d, ['set', 'nr=41', 'nsa=41,71'], env); check('nsa apart', rc == 0 and log(d)[n:] == ['set nr=41 nsa=41,71 dur=0 err=0'], log(d)[n:])
rc, out, err = run(d, ['text'], env); check('text nsa', '5G with a 4G anchor: 41, 71' in out, out)

# 5. kept: tried first, then stored
d = fresh()
rc, out, err = run(d, ['set', 'keep', 'lte=2,66', 'nr=41'], env); j = json.loads(out)
check('keep', rc == 0 and j['result'] == 'kept' and 'keeps it over restarts' in j['says'], out)
check('keep log', log(d) == ['set lte=2,66 nr=41 nsa=41 dur=0 err=0', 'set lte=2,66 nr=41 nsa=41 dur=1 err=0'] and os.path.exists(d + '/modem/perm'), log(d))
# keeping what is in force already: one stored write, no trial
rc, out, err = run(d, ['set', 'keep', 'lte=2,66', 'nr=41'], env); check('keep same', rc == 0 and json.loads(out)['result'] == 'kept' and log(d)[2:] == ['set lte=2,66 nr=41 nsa=41 dur=1 err=0'], log(d))

# 6. no network on the new choice: the old one comes back, also when "keep" was asked, and nothing is stored
for extra in ([], ['keep']):
    d = fresh(); t0 = time.time()
    rc, out, err = run(d, ['set'] + extra + ['wait=20', 'nr=71'], env); j = json.loads(out)
    check('lost %s' % extra, rc == 6 and j['result'] == 'reverted' and 'within 20 seconds' in j['says'], out)
    check('lost log %s' % extra, log(d) == ['set nr=71 nsa=71 dur=0 err=0', 'set nr=%s nsa=%s dur=0 err=0' % (lst(NOW_NR), lst(NOW_NR))] and not os.path.exists(d + '/modem/perm'), log(d))
    check('lost back', show(d, env)['now']['nr'] == NOW_NR)
# the wait is never under 15 s, and a network that comes late within it counts
d = fresh(); rc, out, err = run(d, ['set', 'wait=3', 'nr=41'], {'FAKE_GAP': '5'}); check('late', rc == 0 and 'again after 16 s' in json.loads(out)['says'], out)
# a quick return is not believed before 15 s either
d = fresh(); rc, out, err = run(d, ['set', 'nr=41'], {}); check('min wait', rc == 0 and 'again after 16 s' in json.loads(out)['says'], out)

# 7. the modem refuses
d = fresh(); rc, out, err = run(d, ['set', 'nr=41'], {'FAKE_SET_ERR': '48'}); j = json.loads(out)
check('refused by modem', rc == 4 and j['result'] == 'failed' and 'error 48, invalid argument' in j['says'] and show(d)['now']['nr'] == NOW_NR, out)
# "it is so already" is not a failure
d = fresh(); rc, out, err = run(d, ['set', 'wait=0', 'nr=41'], {'FAKE_SET_ERR': '26'}); check('no effect', rc == 0 and json.loads(out)['result'] == 'set', out)
# the old choice cannot be put back
d = fresh(); rc, out, err = run(d, ['set', 'wait=15', 'nr=71'], dict(env, FAKE_SET_ERR='3', FAKE_SET_ERR_AT='2')); j = json.loads(out)
check('revert fails', rc == 5 and j['result'] == 'failed' and 'Restart the modem' in j['says'], out)
# in force, but the modem will not store it
d = fresh(); rc, out, err = run(d, ['set', 'keep', 'nr=41'], dict(env, FAKE_SET_ERR='82', FAKE_SET_ERR_AT='2')); j = json.loads(out)
check('keep fails', rc == 7 and j['result'] == 'set' and 'would not keep it (error 82, access denied)' in j['says'], out)
# it takes the request and does not act on it
d = fresh(); rc, out, err = run(d, ['set', 'wait=0', 'nr=41'], {'FAKE_IGNORE': '1'}); j = json.loads(out)
check('ignored', rc == 0 and 'did not take the choice exactly as asked' in j['says'] and 'Not tried: no wait' in j['says'], out)

# 8. refused before anything is sent
for args, word in [(['lte=9'], 'cannot use 4G band 9'), (['nr=3'], 'cannot use 5G band 3'), (['nr=41', 'nsa=1'], 'band 1 with a 4G anchor')]:
    d = fresh(); rc, out, err = run(d, ['set'] + args); check('refuse %s' % args, rc == 3 and word in json.loads(out)['says'] and log(d) == [], out)
d = fresh(); rc, out, err = run(d, ['set', 'nr=29']); check('allowed already though not in the list of what it can', rc == 0, out)
for args in (['lte=2,,4'], ['lte='], ['nr=abc'], ['lte=2,'], ['lte=0'], ['lte=257'], ['nr=513'], ['wait=x', 'nr=41'], ['wait=601', 'nr=41'], [], ['keep'], ['first', 'nr=41'], ['nr=41', 'x'], ['lte=2;reboot'], ['nr=41 71']):
    d = fresh(); rc, out, err = run(d, ['set'] + args); check('syntax %s' % args, rc == 1 and out == '' and log(d) == [], (rc, out, err))
d = fresh(); rc, out, err = run(d, ['set', 'first']); check('no first yet', rc == 3 and 'has changed nothing here yet' in json.loads(out)['says'], out)
# not registered: a kept choice cannot be tried, so it is refused unless the trial is waived
never = {'FAKE_NEED_NR': '99'}
d = fresh(); rc, out, err = run(d, ['set', 'keep', 'nr=41'], never); check('keep untried refused', rc == 3 and log(d) == [], out)
d = fresh(); rc, out, err = run(d, ['set', 'keep', 'wait=0', 'nr=41'], never); check('keep untried waived', rc == 0 and len(log(d)) == 2 and 'Not tried' in json.loads(out)['says'], out)
d = fresh(); rc, out, err = run(d, ['set', 'nr=41'], never); check('not registered before', rc == 0 and 'was not registered before either' in json.loads(out)['says'], out)

# 9. no modem
d = fresh(); dead = {'FAKE_DEAD': '1'}
rc, out, err = run(d, ['show'], dead); check('dead show', rc == 0 and json.loads(out) == {'error': 'the modem does not answer'}, out)
rc, out, err = run(d, ['set', 'nr=41'], dead); check('dead set', rc == 2 and json.loads(out)['result'] == 'failed', out)
rc, out, err = run(d, ['text'], dead); check('dead text', rc == 2 and out == '', out)

# 10. on by itself, as the page starts it
d = fresh(); slow = {'FAKE_NEED_NR': '41', 'FAKE_GAP': '40'}
e = dict(os.environ); e.update(slow)
t0 = time.time(); rc, out, err = run(d, ['start', 'lte=2,66', 'nr=41'], slow)
check('start', rc == 0 and out == 'started' and time.time() - t0 < 1.0, (out, time.time() - t0))
s = show(d, slow); check('start working', s['job']['state'] == 'working', s.get('job'))
rc, out, err = run(d, ['start', 'nr=71'], slow); check('start twice', out == 'already going', out)
rc, out, err = run(d, ['set', 'nr=71'], slow); check('set while going', rc == 1 and 'going already' in err, err)
for i in range(400):
    s = show(d, slow)
    if s['job']['state'] == 'done': break
    time.sleep(0.02)
check('start done', s['job']['result'] == 'set' and s['now']['lte'] == [2, 66], s.get('job'))
rc, out, err = run(d, ['start', 'lte=9'], slow)
for i in range(200):
    s = show(d, slow)
    if s['job']['state'] == 'done': break
    time.sleep(0.02)
check('start refused later', out == 'started' and s['job']['result'] == 'refused' and 'band 9' in s['job']['says'], s.get('job'))
rc, out, err = run(d, ['start', 'lte=x'], slow); check('start syntax', rc == 1 and 'lte= takes' in out, out)

# 11. stopped while it waits: the old choice is put back
d = fresh(); wait_env = dict(e); wait_env.update({'FAKE_NEED_NR': '41'})
p = subprocess.Popen([BIN, 'set', 'wait=600', 'nr=71'], cwd=d, env=wait_env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
time.sleep(0.3); p.send_signal(signal.SIGTERM); out, err = p.communicate(timeout=20)
j = json.loads(out.strip()); check('stopped', p.returncode == 6 and j['result'] == 'reverted' and 'stopped while waiting' in j['says'] and show(d, wait_env)['now']['nr'] == NOW_NR, out)
# a job that died without a word
d = fresh(); os.makedirs(d + '/run'); open(d + '/run/state', 'w').write('{"state":"working","result":"","says":"x","at":1}\n'); open(d + '/run/pid', 'w').write('999999\n')
s = show(d); check('dead job', s['job']['state'] == 'done' and s['job']['result'] == 'failed', s['job'])

# 12. with the router's helper: a choice must carry traffic too. The stand-in helper notes each call in "calls" and
# answers as the files beside it say: "before" and "check" hold the exit code, "why" the reason, "slow" makes check hang.
HELPER = """#!/bin/sh
echo "$1 $2" >> calls
case "$1" in
before) exit $(cat before 2>/dev/null || echo 0);;
check) [ -e slow ] && sleep 30; [ -s why ] && cat why; exit $(cat check 2>/dev/null || echo 0);;
back) exit 0;;
esac
"""
def with_helper(before=0, chk=0, why='', slow=False):
    d = fresh()
    open(d + '/after', 'w').write(HELPER); os.chmod(d + '/after', 0o755)
    open(d + '/before', 'w').write('%d\n' % before); open(d + '/check', 'w').write('%d\n' % chk)
    if why: open(d + '/why', 'w').write(why + '\nsecond line\n')
    if slow: open(d + '/slow', 'w').write('x')
    return d
def calls(d):
    try: return open(d + '/calls').read().split('\n')[:-1]
    except FileNotFoundError: return []
env = {'FAKE_NEED_NR': '41', 'FAKE_GAP': '3'}
d = with_helper(); rc, out, err = run(d, ['set', 'lte=2,66', 'nr=41,71'], env); j = json.loads(out)
check('helper ok', rc == 0 and j['result'] == 'set' and 'and the internet works over it' in j['says'] and calls(d) == ['before 10', 'check 150'], (out, calls(d)))
d = with_helper(); rc, out, err = run(d, ['set', 'data=40', 'keep', 'nr=41,71'], env); j = json.loads(out)
check('helper keep', rc == 0 and j['result'] == 'kept' and calls(d) == ['check 40'] and log(d)[-1].endswith('dur=1 err=0') and len(log(d)) == 2, (out, calls(d), log(d)))
d = with_helper(chk=1, why='pings pass but the download "failed"'); rc, out, err = run(d, ['set', 'keep', 'lte=2,66', 'nr=41,71'], env); j = json.loads(out)
check('helper no data', rc == 6 and j['result'] == 'reverted' and 'internet did not work over the new choice (pings pass but the download  failed )' in j['says']
      and 'second line' not in j['says'] and calls(d) == ['check 150', 'back 30'] and show(d, env)['now']['lte'] == NOW_LTE and not os.path.exists(d + '/modem/perm')
      and [l.split(' dur=')[1] for l in log(d)] == ['0 err=0', '0 err=0'], (out, calls(d), log(d)))
d = with_helper(); rc, out, err = run(d, ['set', 'nr=71'], env); j = json.loads(out)       # no network at all: the helper is told
check('helper no network', rc == 6 and 'no network within' in j['says'] and calls(d) == ['before 10', 'back 30'], (out, calls(d)))
d = with_helper(before=1); rc, out, err = run(d, ['set', 'nr=41,71'], env); j = json.loads(out)   # no internet before: nothing to compare with
check('helper not up before', rc == 0 and j['result'] == 'set' and 'internet' not in j['says'] and calls(d) == ['before 10'], (out, calls(d)))
d = with_helper(before=1, chk=1, why='the cellular connection did not come up again'); rc, out, err = run(d, ['set', 'keep', 'nr=41,71'], env); j = json.loads(out)
check('helper keep unproven', rc == 6 and j['result'] == 'reverted' and not os.path.exists(d + '/modem/perm') and calls(d) == ['check 150', 'back 30'], (out, calls(d)))
d = with_helper(chk=1); rc, out, err = run(d, ['set', 'data=0', 'keep', 'nr=41,71'], env); j = json.loads(out)
check('helper data=0', rc == 0 and j['result'] == 'kept' and calls(d) == [], (out, calls(d)))
d = with_helper(chk=1); rc, out, err = run(d, ['set', 'wait=0', 'keep', 'nr=41,71'], env); j = json.loads(out)
check('helper wait=0', rc == 0 and j['result'] == 'kept' and calls(d) == [], (out, calls(d)))
# the lists in force already, to be stored: proven first, and not stored when the proof fails
d = with_helper(); run(d, ['set', 'data=0', 'nr=41,71'], env); os.remove(d + '/calls') if os.path.exists(d + '/calls') else None
open(d + '/check', 'w').write('1\n'); open(d + '/why', 'w').write('nothing leaves the router\n')
rc, out, err = run(d, ['set', 'keep', 'nr=41,71'], env); j = json.loads(out)
check('helper same unproven', rc == 3 and j['result'] == 'refused' and 'not stored' in j['says'] and 'nothing leaves the router' in j['says'] and not os.path.exists(d + '/modem/perm') and calls(d) == ['check 150'], (out, calls(d)))
open(d + '/check', 'w').write('0\n'); rc, out, err = run(d, ['set', 'keep', 'nr=41,71'], env); j = json.loads(out)
check('helper same proven', rc == 0 and j['result'] == 'kept' and 'The internet works over them.' in j['says'] and os.path.exists(d + '/modem/perm'), out)
# a check that never ends is cut off, and the choice taken back
d = with_helper(slow=True); t0 = time.time(); rc, out, err = run(d, ['set', 'data=20', 'nr=41,71'], env); j = json.loads(out)
check('helper hangs', rc == 6 and 'did not end in time' in j['says'] and time.time() - t0 < 10 and calls(d) == ['before 10', 'check 20', 'back 30'] and show(d, env)['now']['nr'] == NOW_NR, (out, calls(d), time.time() - t0))
# stopped while the helper checks: taken back, and the helper is still told
d = with_helper(slow=True); e2 = dict(os.environ); e2.update(env)
p = subprocess.Popen([BIN, 'set', 'data=600', 'nr=41,71'], cwd=d, env=e2, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
for i in range(200):
    if 'check 600' in calls(d): break
    time.sleep(0.02)
time.sleep(0.1); p.send_signal(signal.SIGTERM); out, err = p.communicate(timeout=20); j = json.loads(out.strip())
check('helper stopped', p.returncode == 6 and 'stopped while waiting' in j['says'] and calls(d)[-1] == 'back 30' and show(d, env)['now']['nr'] == NOW_NR, (out, calls(d)))
# not registered, lists in force, keep: cannot be proven, so not stored while the helper is there
d = with_helper(); rc, out, err = run(d, ['set', 'keep', 'nr=' + lst(NOW_NR), 'lte=' + lst(NOW_LTE)], {'FAKE_NEED_NR': '79'}); j = json.loads(out)
check('helper unregistered keep', rc == 3 and j['result'] == 'refused' and calls(d) == [], (out, calls(d)))
rc, out, err = run(fresh(), ['set', 'data=x', 'nr=41']); check('data syntax', rc == 1 and 'data= takes' in err + out, (out, err))

print('band tests: %s' % ('all passed' if not fails else '%d FAILED' % fails))
sys.exit(1 if fails else 0)
