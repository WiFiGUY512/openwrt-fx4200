# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
cd "$(dirname "$0")" || exit 1
rm -f /tmp/nmeagen
gcc -O1 -g -fsanitize=address,undefined -Wall -Wextra -I.. -o /tmp/nmeagen nmeagen.c -lm 2>&1 | grep -v "defined but not used" | head -20
/tmp/nmeagen > /tmp/nmeagen.out; echo "generator rc=$?"
python3 nmeagen.py < /tmp/nmeagen.out
sed -n 1,16p /tmp/nmeagen.out
