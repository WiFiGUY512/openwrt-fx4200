# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
cd "$(dirname "$0")" || exit 1
rm -f /tmp/nmeatest
gcc -O1 -g -fsanitize=address,undefined -Wall -I.. -o /tmp/nmeatest nmeatest.c -lm 2>&1 | grep -v "defined but not used" | head -20
/tmp/nmeatest && bash nmeagen.sh | head -12
