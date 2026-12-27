# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# audit.py: find, in the port's LuCI page files, element children that real LuCI treats in a way a test page may hide.
# LuCI's dom.append takes a list of children as they are (an element is added, anything else becomes text, so a list
# inside the list prints as "[object ...]" and null prints as "null"), but a child that is NOT a list and not an
# element is set as HTML. A plain string child that holds anything from outside (a message, a name from the network,
# an error text) must therefore be given as a one-item list. This prints every E(...) and L.dom.content(...) whose
# children are not a list literal, not a string literal and not a single E(...) call, for a person to look at.
import sys, re
def args(s, i):
    """s[i] is '(' : return the top-level arguments and the index after ')'"""
    out, depth, start, k, q = [], 0, i + 1, i, None
    while k < len(s):
        c = s[k]
        if q:
            if c == '\\': k += 2; continue
            if c == q: q = None
        elif c in '\'"`': q = c
        elif c == '/' and s[k + 1] == '/':
            k = s.index('\n', k); continue
        elif c in '([{': depth += 1
        elif c in ')]}':
            depth -= 1
            if depth == 0: out.append(s[start:k].strip()); return out, k + 1
        elif c == ',' and depth == 1: out.append(s[start:k].strip()); start = k + 1
        k += 1
    return out, k
def literal(a): return re.fullmatch(r"'(?:[^'\\]|\\.)*'", a) is not None
def single_E(a):
    if not a.startswith('E('): return False
    _, end = args(a, 1); return end == len(a)
bad = 0
for p in sys.argv[1:]:
    s = open(p, encoding='utf-8').read()
    for m in re.finditer(r"(?<![A-Za-z0-9_.])(E|L\.dom\.content|L\.dom\.append)\(", s):
        a, _ = args(s, m.end() - 1)
        kids = None
        if m.group(1) == 'E':
            if len(a) >= 3: kids = a[2]
            elif len(a) == 2 and not a[1].startswith('{'): kids = a[1]
        elif len(a) >= 2: kids = a[1]
        if kids is None or kids.startswith('[') or literal(kids) or single_E(kids) or kids in ("''", '[]'): continue
        line = s.count('\n', 0, m.start()) + 1
        print('%s:%d  %s(...,  %s' % (p.split('view/')[-1], line, m.group(1), kids[:150].replace('\n', ' ')))
        bad += 1
print(bad, 'to look at')
