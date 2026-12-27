# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
"""fw2split.py <firmware-2.bin> <outdir> : list and unpack an ath12k firmware-2.bin container
(magic, then entries of: type u32, length u32, data padded to 4 bytes)."""
import struct, sys, os
NAMES = {0: "timestamp", 1: "features", 2: "amss.bin", 3: "m3.bin", 4: "amss_dualmac.bin"}
d = open(sys.argv[1], "rb").read()
magic = b"QCOM-ATH12K-FW\0"
assert d.startswith(magic), d[:16]
o = (len(magic) + 3) & ~3
os.makedirs(sys.argv[2], exist_ok=True)
while o + 8 <= len(d):
    t, n = struct.unpack_from("<II", d, o); o += 8
    body = d[o:o + n]; o += (n + 3) & ~3
    name = NAMES.get(t, "type%d" % t)
    print(t, name, n, body[:8].hex() if t in (0, 1) else "")
    if name.endswith(".bin"):
        open(os.path.join(sys.argv[2], name), "wb").write(body)
