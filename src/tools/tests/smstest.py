# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# smstest.py: fx-sms's decoder against made-up messages. Usage: python3 smstest.py ./fx-sms-host
import json, subprocess, sys
exe = sys.argv[1]; bad = 0
def semi(digits):
    d = digits + ("F" if len(digits) % 2 else "")
    return "".join(d[i + 1] + d[i] for i in range(0, len(d), 2))
def pack7(septets):
    bits = 0; n = 0; out = bytearray()
    for s in septets:
        bits |= s << n; n += 7
        while n >= 8: out.append(bits & 0xFF); bits >>= 8; n -= 8
    if n: out.append(bits & 0xFF)
    return out
GSM = "@£$¥èéùìòÇ\nØø\rÅåΔ_ΦΓΛΩΠΨΣΘΞ\x1bÆæßÉ !\"#¤%&'()*+,-./0123456789:;<=>?¡ABCDEFGHIJKLMNOPQRSTUVWXYZÄÖÑÜ§¿abcdefghijklmnopqrstuvwxyzäöñüà"
EXT = {"^": 0x14, "{": 0x28, "}": 0x29, "\\": 0x2F, "[": 0x3C, "~": 0x3D, "]": 0x3E, "|": 0x40, "€": 0x65}
def septets(text):
    o = []
    for c in text:
        if c in EXT: o += [0x1B, EXT[c]]
        else: o.append(GSM.index(c))
    return o
def deliver(sender, text, ucs2=False, udh=b"", alnum=False):
    first = 0x04 | (0x40 if udh else 0)
    if alnum:
        a = pack7(septets(sender)); oa = "%02X" % (len(a) * 2) + "D0" + a.hex().upper()
    else:
        oa = "%02X" % len(sender.lstrip("+")) + ("91" if sender.startswith("+") else "81") + semi(sender.lstrip("+"))
    scts = semi("261226") + semi("013000") + "4A"      # 2026-12-26 01:30:00, zone -6 h (24 quarters, sign bit set: 0x4A -> "A4" swapped)
    if ucs2:
        body = udh + text.encode("utf-16-be"); udl = len(body); dcs = "08"
    else:
        s = septets(text); fill = (len(udh) * 8 + 6) // 7 if udh else 0
        body = pack7([0] * fill + s); body = udh + body[len(udh):] if udh else body; udl = fill + len(s); dcs = "00"
        if udh:
            whole = int.from_bytes(pack7([0] * fill + s), "little"); mask = (1 << (fill * 7)) - 1
            whole = (whole & ~mask) | int.from_bytes(udh, "little"); body = whole.to_bytes(max(len(body), (fill * 7 + len(s) * 7 + 7) // 8), "little")
    return "07" + "91" + semi("15555550100F"[:11]) + "%02X" % first + oa + "00" + dcs + scts + "%02X" % udl + body.hex().upper()
def check(name, pdu, **want):
    global bad
    r = subprocess.run([exe, "decode", pdu], capture_output=True, text=True, encoding="utf-8")
    try: got = json.loads(r.stdout)
    except Exception: got = {"_raw": r.stdout.strip()}
    miss = {k: (v, got.get(k)) for k, v in want.items() if got.get(k) != v}
    print(("PASS " if not miss else "FAIL ") + name + ("" if not miss else "  " + repr(miss)))
    bad += bool(miss)
# The textbook example every SMS description uses. Its zone byte 08 is the sign bit alone (3GPP TS 23.040: bit 3 of the
# first half is the sign, the digits are then 0 and 0), so the zone is zero; descriptions that call it "+2 h" read it loosely.
check("textbook message", "07911326040000F0040B911346610089F60000208062917314080CC8F71D14969741F977FD07",
      **{"from": "+31641600986", "text": "How are you?", "when": "2002-08-26T19:37:41+00:00"})
check("sender is a name of eight letters ending in @", deliver("Carrier@", "x", alnum=True), **{"from": "Carrier"})   # cannot be told from seven letters and padding: known limit
check("plain text, zone west of Greenwich", deliver("+15555550123", "Your code is 123456."), **{"from": "+15555550123", "text": "Your code is 123456.", "when": "2026-12-26T01:30:00-06:00"})
check("second-table characters", deliver("5551", "a [b] {c} 5€ ~x| \\ ^"), **{"from": "5551", "text": "a [b] {c} 5€ ~x| \\ ^"})
check("quotes and a new line", deliver("5551", 'say "hi"\nplease'), text='say "hi"\nplease')
check("sender is a name", deliver("Carrier", "Welcome", alnum=True), **{"from": "Carrier", "text": "Welcome"})
check("16-bit text with an emoji", deliver("+15555550123", "Héllo 😀 ok", ucs2=True), text="Héllo 😀 ok")
check("part 2 of 3, 7-bit", deliver("+15555550123", "middle part", udh=bytes([5, 0, 3, 0x2A, 3, 2])), text="middle part", ref=0x2A, part=2, parts=3)
check("part 1 of 2, 16-bit, wide reference", deliver("+15555550123", "début", ucs2=True, udh=bytes([6, 8, 4, 0x12, 0x34, 2, 1])), text="début", ref=0x1234, part=1, parts=2)
for name, pdu in [("empty", ""), ("too short", "0791"), ("cut in the address", "07911326040000F0040B9113"), ("cut in the time", "07911326040000F0040B911346610089F600002080"),
                  ("status report kind", "07911326040000F0060B911346610089F6"), ("length says more than is there", "07911326040000F0040B911346610089F60000208062917314080CC8F7")]:
    r = subprocess.run([exe, "decode", pdu], capture_output=True, text=True, encoding="utf-8")
    ok = r.returncode in (0, 1) and "Sanitizer" not in r.stderr and "runtime error" not in r.stderr
    print(("PASS " if ok else "FAIL ") + "damaged: " + name + " -> " + ("not understood" if r.returncode else "decoded what was there")); bad += not ok
# Writing: what "send" would hand to the modem, read back with the same decoder. Nothing is sent.
def enc(number, text):
    r = subprocess.run([exe, "encode", number, text], capture_output=True, text=True, encoding="utf-8")
    return r.returncode, r.stdout.split(), r.stderr
def back(name, number, text, parts=1):
    global bad
    rc, pdus, err = enc(number, text)
    got = [json.loads(subprocess.run([exe, "decode", p], capture_output=True, text=True, encoding="utf-8").stdout or "{}") for p in pdus]
    whole = "".join(g.get("text", "") for g in got)
    ok = rc == 0 and len(pdus) == parts and whole == text and all(g.get("to") == number for g in got) and "Sanitizer" not in err and "runtime error" not in err
    if parts > 1: ok = ok and [g.get("part") for g in got] == list(range(1, parts + 1)) and all(g.get("parts") == parts for g in got) and len({g.get("ref") for g in got}) == 1
    ok = ok and all(len(p) // 2 <= 175 for p in pdus)
    print(("PASS " if ok else "FAIL ") + "write and read back: " + name + ("" if ok else "  rc=%d parts=%d text=%r %s" % (rc, len(pdus), whole[:60], err[:200]))); bad += not ok
def refuse(name, number, text):
    global bad
    rc, pdus, err = enc(number, text)
    ok = rc == 1 and not pdus and "Sanitizer" not in err and "runtime error" not in err
    print(("PASS " if ok else "FAIL ") + "refused: " + name + " (" + err.strip()[:70] + ")"); bad += not ok
back("short, another country's form", "+15555550123", "On my way.")
back("short, local form, odd digit count", "5551234", "ok")
back("second-table characters", "+15555550123", "cost: 5€ [net] {x} ~ | \\ ^")
back("exactly 160 plain characters: one message", "+15555550123", "a" * 160)
back("161 plain characters: two parts", "+15555550123", "b" * 161, parts=2)
back("a euro sign at the edge of a part is not split", "+15555550123", "c" * 152 + "€" + "d" * 20, parts=2)
back("accents and an emoji: 16-bit", "+15555550123", "Héllo 😀 ça va?")
back("exactly 70 16-bit characters: one message", "+15555550123", "ж" * 70)
back("71 16-bit characters: two parts", "+15555550123", "ж" * 71, parts=2)
back("an emoji at the edge of a part is not split", "+15555550123", "ж" * 66 + "😀" + "ж" * 5, parts=2)
back("six parts", "+15555550123", "e" * (153 * 6), parts=6)
refuse("seven parts", "+15555550123", "e" * (153 * 6 + 1))
refuse("letters in the number", "+1555CALLME", "hi")
refuse("a number of two digits", "55", "hi")
refuse("sixteen digits", "+1234567890123456", "hi")
refuse("no text", "+15555550123", "")
refuse("a command in the number", "+1555;reboot", "hi")
print("all pass" if not bad else "%d FAILED" % bad); sys.exit(bad != 0)
