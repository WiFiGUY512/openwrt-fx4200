# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
"""mkboot.py <stock-boot.img> <new-kernel-Image> <out.img> [--dtb file] [--cmdline-add 'words']
Swap the kernel (and optionally the dtb blob) inside a stock FX4200 boot image (Android header v2, no ramdisk).
Output is unsigned: run signboot.py on it afterwards."""
import hashlib, struct, sys
src, kern, out = sys.argv[1:4]
opt = dict(zip(sys.argv[4::2], sys.argv[5::2]))
d = open(src, "rb").read()
assert d[:8] == b"ANDROID!"
ks, ka, rs, ra, ss, sa, ta, page, hv = struct.unpack("<9I", d[8:44])
assert hv == 2 and rs == 0 and ss == 0, (hv, rs, ss)
o = 64 + 512 + 32 + 1024
rec, reco, hsz, dsz, da = struct.unpack("<IQIIQ", d[o:o + 28])
assert rec == 0
al = lambda x: (x + page - 1) // page * page
dtb = d[page + al(ks): page + al(ks) + dsz]
if "--dtb" in opt: dtb = open(opt["--dtb"], "rb").read()
k = open(kern, "rb").read()
h = bytearray(d[:page])
struct.pack_into("<I", h, 8, len(k))
struct.pack_into("<I", h, o + 16, len(dtb))
if "--cmdline-add" in opt:
    c = bytes(h[64:576]).rstrip(b"\0") + b" " + opt["--cmdline-add"].encode(); assert len(c) < 512
    h[64:576] = c.ljust(512, b"\0")
sha = hashlib.sha1()
for part in (k, b"", b"", b"", dtb):
    sha.update(part); sha.update(struct.pack("<I", len(part)))
h[576:608] = sha.digest().ljust(32, b"\0")
pad = lambda b: b + b"\0" * (al(len(b)) - len(b))
img = bytes(h) + pad(k) + pad(dtb)
print("kernel", len(k), "dtb", len(dtb), "image", len(img), "limit", 0x3300000 - 4096)
assert len(img) + 4096 <= 0x3300000, "the image does not fit the boot partition: nothing was written"
open(out, "wb").write(img)
