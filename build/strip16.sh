#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
W=${W:-$(cd "$(dirname "$0")/.." && pwd)}
# strip16.sh : debug info out of the 6.16 modules (copies in build/ath12k-6.16/s/)
D=$W/build/ath12k-6.16; mkdir -p $D/s
for m in compat cfg80211 mac80211 ath12k; do ~/fx4200/clang/bin/llvm-strip --strip-debug -o $D/s/$m.ko $D/$m.ko; done; ls -la $D/s | cut -c24-
