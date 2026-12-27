# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# bpchk16.sh [dir] : check the modules built from backports 6.16 (or the copies in [dir]) against kernel k3:
# every undefined symbol must be exported by the kernel (out3 vmlinux.symvers / Module.symvers) or by one of these
# modules, with the same CRC (the kernel uses MODVERSIONS); vermagic must be the kernel's.
export PATH=$HOME/fx4200/clang/bin:$PATH
B=~/fx4200/bp/backports-6.16; O=~/fx4200/out3
grep -i -E "undefined|WARNING: modpost|warning:" ~/fx4200/bp.log | sort | uniq -c | head -20 | cut -c1-220
KV=$(cat $O/include/config/kernel.release); echo "kernel release: $KV"
cat $O/vmlinux.symvers $O/Module.symvers | sort -u > /tmp/k.symvers
bad=0
for m in compat/compat.ko net/wireless/cfg80211.ko net/mac80211/mac80211.ko drivers/net/wireless/ath/ath12k/ath12k.ko; do
	M=$B/$m; [ -n "$1" ] && M=$1/$(basename $m)
	u=$(llvm-nm -u $M | awk '{print $2}' | sort -u); n=0; miss=""; fromk=0; fromb=0
	for s in $u; do
		if grep -q -P "\t$s\t" /tmp/k.symvers && ! grep -q -P "\t$s\t$B/" $B/Module.symvers; then fromk=$((fromk+1))
		elif grep -q -P "\t$s\t" $B/Module.symvers; then fromb=$((fromb+1))
		else n=$((n+1)); miss="$miss $s"; fi
	done
	# CRCs the module recorded (__versions) against the kernel's
	modprobe --dump-modversions $M 2>/dev/null | awk '{print $2"\t"$1}' | sort > /tmp/m.ver
	crcbad=$(awk -F'\t' 'NR==FNR { c[$2]=$1; next } ($1 in c) && (c[$1]+0 != 0) { if (tolower(c[$1]) != tolower($2)) print $1 }' /tmp/k.symvers /tmp/m.ver | tr '\n' ' ')
	vm=$(modinfo -F vermagic $M)
	echo "$(basename $m): $(echo "$u" | wc -w) undefined: $fromk from the kernel, $fromb from these modules, $n not provided:$miss"
	echo "   CRC entries $(wc -l < /tmp/m.ver), mismatching the kernel: ${crcbad:-none}"
	echo "   vermagic: $vm ; depends: $(modinfo -F depends $M)"
	case "$vm" in "$KV "*) ;; *) echo "   VERMAGIC DIFFERS from $KV"; bad=1;; esac
	[ $n -eq 0 ] && [ -z "$crcbad" ] || bad=1
done
echo "result: $([ $bad -eq 0 ] && echo OK || echo PROBLEMS)"
