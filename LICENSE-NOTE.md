# Licence note

**GPL-2.0-only, chosen by the owner on 2026-12-27.** Copyright (C) 2026 Christopher Griffin. The text is in
`LICENSE`. It covers everything in this repository, documentation included, except where a file names another
licence itself. This note lists what is in the tree, which parts carry which licence line, and which parts
are bound by the licence of the project they change.

Why this one: it is what Linux and most of OpenWrt use, so nothing needs relicensing on the way upstream.
Where a file says "GPL-2.0-or-later", that stays: it is compatible with a GPL-2.0-only repository.

Our own scripts, C sources, LuCI views and build files each carry two lines at their top,
`SPDX-License-Identifier: GPL-2.0-only` and the copyright line. Files that cannot carry a comment (JSON) and
the documentation carry none and fall under the sentence above. Patches carry none either: a patch has the
licence of the code it changes.

## Part by part

| Part | Whose writing | Licence line in the files today | What applies |
|---|---|---|---|
| `docs/`, `README.md`, the other top-level notes | Own | none | GPL-2.0-only, by the statement in `README.md` |
| `src/tools/*.c`, `fxq.h`, the test set-ups | Own | GPL-2.0-only | As they say |
| `src/tools/fxfont.h` | Generated letter tables, made by `src/tools/mkfont.py` from Liberation Sans 2.1.5 | SIL OFL 1.1, named in the file's header | **SIL Open Font License 1.1** (`src/tools/LICENSE.OFL-1.1.txt`), with the font's copyright lines kept in the header. The generator `mkfont.py` is own code |
| `src/files/**` (scripts, LuCI views, netifd handlers), `build/` | Own | GPL-2.0-only (JSON files: none) | As they say. LuCI itself is Apache-2.0; its views are loaded, not linked |
| `src/patches-vendor-kernel/*.diff` | Own changes to GPL code (Linux, backports) | none | **GPL-2.0-only**, fixed by the code they change. They contain a few context lines of that code |
| `native/patches/*.diff`, `native/openwrt/target/.../patches-6.18/*.patch` | Own changes to Linux | New C files inside them say GPL-2.0; binding files follow the kernel's rule | **GPL-2.0-only** for code. New device tree bindings are normally dual `GPL-2.0-only OR BSD-2-Clause`; check each new binding before sending |
| IPA files added by the patches (`ipa_reg-v6.0.c`, `ipa_data-v6.0.c`) | Own, made from mainline's files for the neighbouring version | GPL-2.0, with the mainline files' copyright line kept | GPL-2.0. The kept copyright line is right, because the files derive from those |
| `native/sdx75-inseego-fx4200.dts` and its copy in the target | Own, built on mainline's `sdx75-idp.dts` | BSD-3-Clause, with Qualcomm's copyright line from the mainline file | BSD-3-Clause, as mainline's Qualcomm board files. Keep both lines |
| `native/board/board-own-parts.dts` | Own | BSD-3-Clause | As it says |
| `native/openwrt/target/linux/qualcommmdm/**` (Makefiles, image scripts, board.d, upgrade script) | Own | GPL-2.0-only | As they say; this is OpenWrt's licence for such files |
| `native/openwrt/package/utils/qcom-abslot/` | Own | GPL-2.0-or-later | As it says |
| `native/openwrt/package/utils/qcom-modem-boot/` | Own | GPL-2.0-or-later | As it says |
| `native/openwrt/package/libs/qrtr/`, `utils/tqftpserv/` | Own packaging of other people's upstream projects | Makefiles GPL-2.0-or-later; the packaged sources are BSD-3-Clause and are downloaded at build time, not included | Makefiles as they say |
| `native/openwrt/package/utils/tqftpserv/patches/100-*.patch` | Own change to tqftpserv's build file | none | BSD-3-Clause, fixed by the project it changes |
| `native/openwrt/tree-patches/*.patch` | Own changes to OpenWrt's files | none | GPL-2.0-only, fixed by OpenWrt |
| `native/boot/init`, `native/*.md` | Own | GPL-2.0-only on the script, none on the notes | GPL-2.0-only |

## What is deliberately absent, so that no licence question arises

- No Qualcomm or Inseego programs, libraries, kernel modules, firmware, board data or configuration files.
- No copies of upstream Linux patches by other authors (the backports are named by commit id in
  `native/README.md`).
- No vendor device tree text.
- No signing key.

## Before sending anything upstream

- New device tree bindings are normally dual `GPL-2.0-only OR BSD-2-Clause`: check each new binding.
- `src/tools/fxfont.h` was generated from Liberation Sans 2.1.5 under the SIL Open Font License 1.1
  (`src/tools/LICENSE.OFL-1.1.txt`); keep the font's copyright lines in its header.
