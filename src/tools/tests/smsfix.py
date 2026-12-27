# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# smsfix.py: a made-up message store as fx-sms would report it, for the Messages page's stand-in test. python3 smsfix.py ./fx-sms-host > fixture.json
import json, subprocess, sys
src = open(__file__.replace("smsfix.py", "smstest.py"), encoding="utf-8").read().split("def check")[0].replace("exe = sys.argv[1]; bad = 0", "")
exec(src)
exe = sys.argv[1]
def dec(pdu): return json.loads(subprocess.run([exe, "decode", pdu], capture_output=True, text=True, encoding="utf-8").stdout)
msgs = []
def add(kind, pdu, store="SIM"):
    msgs.append({"store": store, "index": len(msgs), "kind": kind, "understood": True, "message": dec(pdu)})
add("received, read", deliver("Carrier", "Welcome to the network.", alnum=True))
long = ["Your bill is ready. The amount due is $0.00 <b>not bold</b> & \"quoted\". ", "Part two continues here with more words to fill the line, ", "and part three ends it. €5 ~ [ok]"]
for i in (2, 0, 1): add("received, read", deliver("+15555550123", long[i], udh=bytes([5, 0, 3, 0x2A, 3, i + 1])))
add("received, not read", deliver("+15555550188", "Héllo 😀 are you there?", ucs2=True))
add("received, read", deliver("5551", "Part 1 of 2 only: the second never came. ", udh=bytes([5, 0, 3, 0x07, 2, 1])))
msgs.append({"store": "modem", "index": 9, "kind": "received, read", "understood": False})
print(json.dumps({"stamp": 0, "messages": msgs, "count": len(msgs), "not_read": 1}, ensure_ascii=False))
