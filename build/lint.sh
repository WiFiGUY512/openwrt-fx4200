#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
W=${W:-$(cd "$(dirname "$0")/.." && pwd)}
# lint.sh: shellcheck over the port's own shell scripts (warnings and errors only; -s dash is the nearest to BusyBox ash)
# Left out on purpose, beside the notes that do not fit BusyBox: SC1007 ("a= b= c=" sets several names to nothing, as meant)
# and SC2254 (a case pattern held in a name is meant as a pattern). What it still prints is listed in docs/building.md.
command -v shellcheck >/dev/null || sudo -n apt-get install -y -q shellcheck >/dev/null 2>&1
cd $W/owrt/files
F=$(grep -rlE '^#!/bin/sh' usr/sbin etc/init.d etc/hotplug.d etc/uci-defaults lib sbin 2>/dev/null)
echo "$(echo "$F" | wc -l) scripts"
shellcheck -s dash -S warning -e SC2034,SC1090,SC1091,SC2039,SC3043,SC2086,SC2046,SC2166,SC2015,SC3037,SC2059,SC2162,SC2012,SC2013,SC2009,SC2010,SC2181,SC2155,SC3045,SC2154,SC3010,SC3020,SC1007,SC2254 -f gcc $F 2>&1 | sed 's/: warning:/ W/; s/: error:/ E/' | cut -c1-190
