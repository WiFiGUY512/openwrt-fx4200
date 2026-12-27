# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
"""signboot.py <in.img> <out.img> [extra cmdline words]
Re-sign a Qualcomm LE boot image the way the stock FX4200 image is signed: two passes of
sha256 + RSA PKCS#1 v1.5, each signature padded to 2048 bytes. Optionally appends words to the header cmdline."""
import hashlib, os, struct, subprocess, sys, tempfile
# The signing key is not in this repository. Set FX_BOOT_KEY to the path of your own copy of the private key
# that your unit's boot loader trusts (see docs/boot-and-slots.md and docs/building.md).
KEY = os.environ.get("FX_BOOT_KEY") or sys.exit("set FX_BOOT_KEY to the path of the signing key")
def image_end(d):
    k, _, r, _, s, _, _, page, hv = struct.unpack("<9I", d[8:44])
    o = 64 + 512 + 32 + 1024
    rec, _, _, dtb, _ = struct.unpack("<IQIIQ", d[o:o + 28])
    al = lambda x: (x + page - 1) // page * page
    return page + al(k) + al(r) + al(s) + al(rec) + al(dtb)
def sign(blob):
    with tempfile.TemporaryDirectory() as t:
        h = os.path.join(t, "h"); s = os.path.join(t, "s")
        open(h, "wb").write(hashlib.sha256(blob).digest())
        subprocess.run(["openssl", "pkeyutl", "-sign", "-in", h, "-inkey", KEY, "-out", s,
                        "-pkeyopt", "digest:sha256", "-pkeyopt", "rsa_padding_mode:pkcs1"], check=True)
        return open(s, "rb").read().ljust(2048, b"\0")
d = bytearray(open(sys.argv[1], "rb").read())
end = image_end(d)
img = d[:end]
if len(sys.argv) > 3:
    cmd = bytes(img[64:64 + 512]).rstrip(b"\0") + b" " + " ".join(sys.argv[3:]).encode()
    assert len(cmd) < 512
    img[64:64 + 512] = cmd.ljust(512, b"\0")
out = bytes(img); out += sign(out); out += sign(out)
open(sys.argv[2], "wb").write(out)
print("image end", end, "signed size", len(out), "sha256", hashlib.sha256(out).hexdigest()[:16])
