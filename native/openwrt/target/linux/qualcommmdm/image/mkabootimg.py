#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
"""Pack a kernel and a device tree into an Android boot image, header version 2.

Layout (all little endian, every part padded to the page size):
  header page | kernel | device tree
No ramdisk, no second stage, no recovery overlay.
"""

import argparse
import hashlib
import struct

HEADER_V2_SIZE = 1660


def pad(data, page):
    return data + b"\0" * (-len(data) % page)


def main():
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--kernel", required=True)
    p.add_argument("--dtb", required=True)
    p.add_argument("--output", required=True)
    p.add_argument("--cmdline", default="")
    p.add_argument("--pagesize", type=int, default=4096)
    p.add_argument("--base", type=lambda x: int(x, 0), default=0x80000000)
    p.add_argument("--kernel-offset", type=lambda x: int(x, 0), default=0x8000)
    p.add_argument("--tags-offset", type=lambda x: int(x, 0), default=0x100)
    p.add_argument("--dtb-offset", type=lambda x: int(x, 0), default=0x1F00000)
    a = p.parse_args()

    with open(a.kernel, "rb") as f:
        kernel = f.read()
    with open(a.dtb, "rb") as f:
        dtb = f.read()
    cmdline = a.cmdline.encode()
    if len(cmdline) >= 512 + 1024:
        raise SystemExit("kernel command line too long")

    # The id covers every part and its length, in header order; absent parts count as empty.
    digest = hashlib.sha1()
    for part in (kernel, b"", b"", b"", dtb):
        digest.update(part)
        digest.update(struct.pack("<I", len(part)))

    header = struct.pack(
        "<8s10I16s512s32s1024sIQIIQ",
        b"ANDROID!",
        len(kernel), a.base + a.kernel_offset,
        0, 0,                       # ramdisk size, address
        0, 0,                       # second stage size, address
        a.base + a.tags_offset,
        a.pagesize,
        2,                          # header version
        0,                          # os version
        b"",                        # product name
        cmdline[:512],
        digest.digest(),
        cmdline[512:],
        0, 0,                       # recovery overlay size, offset
        HEADER_V2_SIZE,
        len(dtb), a.base + a.dtb_offset,
    )
    assert len(header) == HEADER_V2_SIZE

    with open(a.output, "wb") as f:
        f.write(pad(header, a.pagesize))
        f.write(pad(kernel, a.pagesize))
        f.write(pad(dtb, a.pagesize))


if __name__ == "__main__":
    main()
