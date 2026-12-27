# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
W=${W:-$(cd "$(dirname "$0")/.." && pwd)}
# bprepro16.sh : prove the 6.16 build from nothing: set the worked-on tree aside, unpack the tarball again,
# run bpfix16.sh, bp.sh 6.16 and bpchk16.sh. The old tree is kept as backports-6.16.before (removed on the next run).
X=$(cd "$(dirname "$0")" && pwd); cd ~/fx4200/bp || exit 1
rm -rf backports-6.16.before; [ -d backports-6.16 ] && mv backports-6.16 backports-6.16.before
tar xf backports-6.16.tar.xz || exit 1
echo "unpacked: $(find backports-6.16 -type f | wc -l) files, .orig: $(find backports-6.16 -name '*.orig' | wc -l), .ko: $(find backports-6.16 -name '*.ko' | wc -l)"
echo "== bpfix16.sh"; bash $X/bpfix16.sh 2>&1 | tail -8
echo "== bp.sh 6.16"; bash $X/bp.sh 6.16
echo "== warnings in the log: $(grep -c 'warning:' ~/fx4200/bp.log)"; grep 'warning:' ~/fx4200/bp.log | sort | uniq -c | head
echo "== bpchk16.sh (build tree)"; bash $X/bpchk16.sh
echo "== bpchk16.sh (copies in build/ath12k-6.16)"; bash $X/bpchk16.sh $W/build/ath12k-6.16 | tail -1
cd backports-6.16; for m in compat/compat.ko net/wireless/cfg80211.ko net/mac80211/mac80211.ko drivers/net/wireless/ath/ath12k/ath12k.ko; do cmp $m $W/build/ath12k-6.16/$(basename $m) && echo "copied: $(basename $m) $(stat -c %s $m) bytes"; done
