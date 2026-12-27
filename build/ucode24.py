# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
"""ucode24.py ARCH OUT: fetch OpenWrt 24.10.8's ucode with the modules a newer program may need (the owner's Wi-Fi manager agent does) and every library
they link against, from downloads.openwrt.org, into OUT/{bin/ucode, lib/, lib/ucode/, ucode}. The folder runs
beside a 23.05 userland as /opt/owrt-ucode24: the system's own ucode, libraries and modules stay as they are.
ARCH is the package architecture: aarch64_generic for the unit, x86_64 for the LuCI lab's virtual router."""
import sys, gzip, urllib.request, os, re, tarfile, io, shutil
arch, out = sys.argv[1], sys.argv[2]
base = "https://downloads.openwrt.org/releases/24.10.8/packages/%s/" % arch
mods = "fs uci ubus uloop uclient math log digest socket rtnl nl80211 struct".split()
want = ["ucode"] + ["ucode-mod-" + m for m in mods] + ["libustream-mbedtls"]
# the C library and the compiler's support library are the system's own: the same musl serves both releases
skip = {"libc", "kernel", "libgcc1", "libpthread", "librt", "libatomic1"}
tmp = out + ".tmp"; shutil.rmtree(tmp, ignore_errors=True); os.makedirs(tmp)
idx = {}
for feed in ("base", "packages"):
    data = gzip.decompress(urllib.request.urlopen(base + feed + "/Packages.gz", timeout=60).read()).decode()
    for blk in data.split("\n\n"):
        d = dict(re.findall(r"^(\S+): (.*)$", blk, re.M))
        if "Package" in d:
            d["_url"] = base + feed + "/" + d["Filename"]; idx.setdefault(d["Package"], d)
            for p in d.get("Provides", "").split(","):
                if p.strip(): idx.setdefault(p.strip(), d)
todo = list(want); done = {}
while todo:
    n = todo.pop().split()[0]
    if n in done or n in skip: continue
    d = idx.get(n)
    if not d: print("NOT FOUND", n); continue
    done[n] = d
    print("%-24s %-28s deps: %s" % (d["Package"], d["Version"], d.get("Depends", "")))
    for dep in d.get("Depends", "").split(","):
        if dep.strip(): todo.append(dep.strip())
total = 0
for n, d in done.items():
    raw = urllib.request.urlopen(d["_url"], timeout=120).read(); total += len(raw)
    with tarfile.open(fileobj=io.BytesIO(raw), mode="r:gz") as t:
        data = t.extractfile([m for m in t.getmembers() if m.name.strip("./").startswith("data.tar")][0]).read()
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as t:
        t.extractall(os.path.join(tmp, d["Package"]))
shutil.rmtree(out, ignore_errors=True)
for d in ("bin", "lib/ucode", "share/ucode"): os.makedirs(os.path.join(out, d))
for root, dirs, files in os.walk(tmp):
    for f in files + [x for x in dirs if os.path.islink(os.path.join(root, x))]:
        p = os.path.join(root, f); rel = root.split(os.sep + "usr" + os.sep, 1)[-1] if os.sep + "usr" + os.sep in root else ""
        if f == "ucode" and root.endswith("bin"): shutil.copy(p, out + "/bin/ucode")
        elif rel.startswith("lib/ucode") and f.endswith(".so"): shutil.copy(p, out + "/lib/ucode/" + f)
        elif rel.startswith("share/ucode"):
            dst = os.path.join(out, rel); os.makedirs(dst, exist_ok=True); shutil.copy(p, dst + "/" + f)
        elif ".so" in f:
            dst = out + "/lib/" + f
            if os.path.islink(p): os.path.lexists(dst) or os.symlink(os.readlink(p), dst)
            else: shutil.copy(p, dst)
shutil.rmtree(tmp)
os.chmod(out + "/bin/ucode", 0o755)
print("fetched %d packages, %d kB; modules: %s" % (len(done), total // 1024, " ".join(sorted(os.listdir(out + "/lib/ucode")))))
print("libraries: " + " ".join(sorted(os.listdir(out + "/lib"))))
with open(out + "/VERSIONS", "w") as f:
    f.write("OpenWrt 24.10.8 packages, %s\n" % arch + "".join("%s %s\n" % (d["Package"], d["Version"]) for d in sorted(done.values(), key=lambda d: d["Package"])))
