#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# build.sh: build the band tool. First for this machine against the made-up modem (fakeq.h), with the address and
# undefined-behaviour checkers on, and run its tests; then for the router (fx-band, beside this script).
# Needs gcc with the sanitizer libraries, python3 and gcc-aarch64-linux-gnu.
cd "$(dirname "$0")/.." || exit 1
T=$(mktemp -d)
gcc -O1 -g -fsanitize=address,undefined -fno-sanitize-recover=undefined -Wall -Wextra -include bandlab/fakeq.h -DTICK_MS=5 -DETC_DIR='"etc"' -DRUN_DIR='"run"' -DAFTER_CMD='"./after"' \
	-o $T/fx-band-host fxband.c || exit 1
python3 bandlab/test.py $T/fx-band-host || exit 1
rm -rf $T
aarch64-linux-gnu-gcc -O2 -static -s -Wall -Wextra -o bandlab/fx-band fxband.c && ls -la bandlab/fx-band
