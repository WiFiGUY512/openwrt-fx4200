# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
set -e
W=${W:-$(cd "$(dirname "$0")/.." && pwd)}
S=$HOME/fx4200/rootfs_b
sudo -n apt-get install -y -q mtd-utils >/dev/null 2>&1 || true
# FXIB = the OpenWrt image builder the userland comes from (default: 23.05.4), FXXPKG = more packages, FXTAG = a name
# for a second build beside the main one (root ~/fx4200/owrt-root$FXTAG, image build/owrt$FXTAG-rootfs.ubifs): see compose24.sh
cd ${FXIB:-$HOME/fx4200/ib/ib}
rm -rf ~/fx4200/files; cp -r $W/owrt/files ~/fx4200/files; rm -f ~/fx4200/files/README.md
# Files the image needs that the public copy of the overlay leaves out (its README.md says where each comes from):
# better to stop here with their names than at a chmod near the end, or with an image that lacks one.
miss=; for f in usr/sbin/ubiattach usr/sbin/ubidetach usr/sbin/fx-band usr/sbin/fx-lcd usr/sbin/fx-loc usr/sbin/fx-radio usr/sbin/fx-rmnet usr/sbin/fx-sms usr/bin/jool usr/bin/jool_siit \
	etc/init.d/sysntpd etc/dropbear/authorized_keys etc/fx/stock-passwd etc/fx/stock-group lib/firmware/rtl_nic/rtl8168h-2.fw; do
	[ -e ~/fx4200/files/$f ] || { echo "STOP: the overlay has no $f"; miss=1; }
done; [ -z "$miss" ] || exit 1
chmod +x ~/fx4200/files/etc/hotplug.d/*/* ~/fx4200/files/etc/init.d/* ~/fx4200/files/usr/sbin/* ~/fx4200/files/etc/uci-defaults/*
# Wi-Fi key: built in from keys/wifi-key.txt (never in the repository) so it stays the same across reflashes; only
# a build without that file falls back to a random key on first start.
[ -s $W/keys/wifi-key.txt ] && { mkdir -p ~/fx4200/files/etc/fx; tr -d '\r\n' < $W/keys/wifi-key.txt > ~/fx4200/files/etc/fx/wifi-key; echo >> ~/fx4200/files/etc/fx/wifi-key; chmod 600 ~/fx4200/files/etc/fx/wifi-key; }
make image PROFILE=generic FILES=$HOME/fx4200/files PACKAGES="luci ethtool ip-full ip-bridge vxlan iperf3 coreutils-stty tcpdump strace ucode-mod-nl80211 ucode-mod-rtnl ucode-mod-uloop wireless-regdb iwinfo bird2 bird2c chrony tc-tiny -procd-ujail $FXXPKG" > ~/fx4200/ib.log 2>&1 || { grep -m5 -iE 'error|unknown package|cannot' ~/fx4200/ib.log; exit 1; }
T=$(ls bin/targets/armsr/armv8/*rootfs.tar.gz | head -1); echo "rootfs tar: $T $(stat -c %s $T)"
R=$HOME/fx4200/owrt-root$FXTAG; sudo rm -rf $R; mkdir -p $R; sudo tar -xzf $T -C $R
# Everything that came from owrt/files belongs to root, whoever owned it on the build machine: a key file owned by
# another user once made dropbear refuse the key.
( cd ~/fx4200/files && find . -mindepth 1 ) | while IFS= read -r p; do sudo chown -h root:root "$R/$p"; done
# chronyd is there for /lib/fx/time.sh (GPS among the time candidates), which starts it from sysntpd. Its own start
# script and its interface hook stay off: with them it would keep the time beside ntpd.
sudo rm -f $R/etc/rc.d/S*chronyd $R/etc/rc.d/K*chronyd $R/etc/hotplug.d/iface/20-chrony
sudo rm -rf $R/lib/modules; sudo mkdir -p $R/lib/modules; sudo cp -a $S/lib/modules/. $R/lib/modules/
sudo sh -c "rm -f $R/etc/modules.d/* $R/etc/modules-boot.d/*"
sudo mkdir -p $R/opt/fx/bin $R/opt/fx/lib
# VXLAN: the settings side is OpenWrt's own package "vxlan" (in PACKAGES above, with OpenWrt's kmod-vxlan as its
# dependency, whose module files went with the image builder's kernel a few lines up). The module for our kernel is
# built by vxlan.sh (Qualcomm's config has it off) and loaded at start-up as kmod-vxlan's own file would.
[ -f $W/build/vxlan.ko ] && { K=$(ls $R/lib/modules | grep "^5\.15\.[0-9]" | head -1); sudo cp $W/build/vxlan.ko $R/lib/modules/$K/vxlan.ko; sudo sh -c "echo vxlan > $R/etc/modules.d/50-vxlan"; }
# Open Wi-Fi stack for kernels started with fxwifi=open (k3 on): backports 6.16 modules (wsl/bpfix16.sh, bp.sh 6.16,
# strip16.sh), michael_mic (wsl/mmic.sh), and the open QCN9274 firmware from linux-firmware (firmware-2.bin plus its
# two AMSS images split out by fw2split.py: this kernel's MHI loads them by file name). fx-wifi-open uses them.
if [ -f $W/build/ath12k-6.16/s/ath12k.ko ]; then
	K=$(ls $R/lib/modules | grep "^5\.15\.[0-9]" | head -1); FW=$R/lib/firmware/ath12k/QCN9274/hw2.0
	sudo mkdir -p $R/lib/modules/$K/open16 $FW
	sudo cp $W/build/ath12k-6.16/s/*.ko $W/build/k3-mods/michael_mic.ko $R/lib/modules/$K/open16/
	# OpenWrt's own hostapd (wpad-mbedtls 2023-09-08 from the 23.05.4 feed, binary kept in build/owrt-wpad/), beside
	# Qualcomm's: fx-wifi-open prefers it (Qualcomm's build made the AP send at 20 MHz only on the open driver).
	# and OpenWrt 24.10's (hostapd 2.11+, knows Wi-Fi 7) with the libraries it links against, in its own folder
	# (wsl/wpad24.py fetches, wsl/wpad24pack.sh packs): fx-wifi-open takes it first
	[ -z "$FXTAG" ] && [ -f $W/build/owrt-wpad24/wpad24.tgz ] && { sudo rm -rf $R/opt/owrt-wpad24 $R/opt/w24; sudo tar xzf $W/build/owrt-wpad24/wpad24.tgz -C $R/opt; sudo mv $R/opt/w24 $R/opt/owrt-wpad24; sudo chown -R root:root $R/opt/owrt-wpad24; sudo chmod 755 $R/opt/owrt-wpad24/wpad; }
	[ -z "$FXTAG" ] && [ -f $W/build/owrt-wpad/wpad ] && { sudo mkdir -p $R/opt/owrt-wpad; sudo cp $W/build/owrt-wpad/wpad $R/opt/owrt-wpad/wpad; sudo chmod 755 $R/opt/owrt-wpad/wpad; sudo ln -sf wpad $R/opt/owrt-wpad/hostapd; sudo ln -sf wpad $R/opt/owrt-wpad/wpa_supplicant; }
	sudo cp $W/build/fw-ath12k/firmware-2.bin $W/build/fw-ath12k/split/amss.bin $W/build/fw-ath12k/split/amss_dualmac.bin $W/build/fw-ath12k/Notice.txt $FW/
fi
sudo cp $S/sbin/abctl $R/opt/fx/bin/
for l in libabctl.so.0 libgpt.so.0 libgthread-2.0.so.0 libglib-2.0.so.0 libstdc++.so.6 libgcc_s.so.1 libpcre2-8.so.0 libintl.so.8 libiconv.so.2 libffi.so.8; do f=$(find $S/lib $S/usr/lib -maxdepth 1 -name "$l*" | head -3); [ -n "$f" ] && sudo cp -L $(find $S/lib $S/usr/lib -maxdepth 1 -name "$l" | head -1) $R/opt/fx/lib/ 2>/dev/null || echo "no $l"; done
readelf -d $S/usr/lib/libglib-2.0.so.0 $S/usr/lib/libabctl.so.0 $S/usr/lib/libgpt.so.0 2>/dev/null | grep NEEDED | sort -u | tr '\n' ' '; echo
sudo ln -sf ../init.d/fx-deadman $R/etc/rc.d/S00fx-deadman; sudo ln -sf ../init.d/fx-hw $R/etc/rc.d/S05fx-hw
# Qualcomm pieces taken from the stock firmware (built by wsl/wifipack.sh, modempack.sh, ipacm.sh, slib.sh): Wi-Fi stack,
# modem helpers, packet-engine config service, stock C runtime for them, the modem file-server folder tree.
for b in wifi-ov modem-ov ipacm-ov slib-ov system-rfs; do sudo tar --no-same-owner -xzf $W/build/$b.tgz -C $R; done
# A 24.10 userland has a hostapd that knows Wi-Fi 7 as its own package (wpad): keep it where OpenWrt puts it
# (/usr/sbin/hostapd -> wpad). Qualcomm's two programs from the bundle above move aside, for its own stack only.
if [ -n "$FXTAG" ] && [ -f $R/usr/sbin/wpad ]; then
	for b in hostapd wpa_supplicant; do [ -L $R/usr/sbin/$b ] || sudo mv $R/usr/sbin/$b $R/usr/sbin/$b.qca; sudo ln -sf wpad $R/usr/sbin/$b; done
fi
sudo cp $W/build/stock-sbin-wifi $R/sbin/wifi.qca; sudo cp $R/sbin/wifi $R/sbin/wifi.owrt; sudo cp $R/sbin/wifi.fx $R/sbin/wifi; sudo rm -f $R/sbin/wifi.fx; sudo chmod 755 $R/sbin/wifi $R/sbin/wifi.qca $R/sbin/wifi.owrt $R/lib/netifd/wireless/fxopen.sh $R/lib/netifd/wireless/mac80211.sh
sudo cp $S/etc/gpfspath_le_oem_config.xml $R/etc/; sudo sh -c "printf '/lib:/usr/lib:/usr/local/lib:/opt/nvtl/lib\n' > $R/etc/ld-musl-aarch64.path"
# OpenWrt's qmicli with its own libraries, apart from the stock glib the Qualcomm tools use (fx-qmi).
sudo mkdir -p $R/opt/qmi; for f in qmi-utils libqmi libqrtr-glib glib2 libpcre2 libattr libffi libmbim; do tar -xzOf $W/build/ipk.tgz --wildcards "ipk/${f}_*.ipk" | tar -xzOf - ./data.tar.gz | sudo tar --no-same-owner -xzf - -C $R/opt/qmi; done
# OpenWrt's openssl command with its own libraries (fx-openssl), for a password on the support file: kept apart
# from the stock libcrypto that the Qualcomm tools were built for.
sudo mkdir -p $R/opt/ossl; for f in openssl-util libopenssl3 libopenssl-conf; do tar -xOf $W/build/ossl-ipk.tar --wildcards "ossl-ipk/${f}_*.ipk" | tar -xzOf - ./data.tar.gz | sudo tar --no-same-owner -xzf - -C $R/opt/ossl; done
sudo rm -rf $R/opt/ossl/etc/init.d $R/opt/ossl/etc/config; [ -x $R/opt/ossl/usr/bin/openssl ] || { echo "FAIL: no openssl in /opt/ossl"; exit 1; }
sudo ln -sf ../init.d/fx-radio $R/etc/rc.d/S96fx-radio; sudo ln -sf ../init.d/fx-radio $R/etc/rc.d/K10fx-radio; sudo ln -sf ../init.d/fx-ledd $R/etc/rc.d/S11fx-ledd; sudo ln -sf ../init.d/fx-lcdd $R/etc/rc.d/S12fx-lcdd
sudo chown -R root:root $R/opt $R/system $R/usr/sbin $R/sbin $R/etc/fx $R/etc/data $R/etc/misc 2>/dev/null; sudo chown root:root $R $R/etc $R/usr $R/usr/bin $R/usr/lib $R/lib
sudo chmod 755 $R/opt/fx/slib/* $R/usr/sbin/fx-* $R/usr/sbin/ubiattach $R/usr/sbin/ubidetach
sudo chmod 755 $R/opt/fx/bin/abctl $R/opt/fx/lib/*; sudo chown -R root:root $R/lib/modules $R/opt/fx $R/etc/dropbear; sudo chmod 700 $R/etc/dropbear; sudo chmod 600 $R/etc/dropbear/authorized_keys
ls $R/opt/fx/lib | tr '\n' ' '; echo; ls $R/etc/rc.d | tr '\n' ' '; echo; sudo du -sh $R
# LuCI asks for its page files with the tag of its own package, which does not change when only our pages do: give each
# build a tag of its own, or browsers go on showing the pages of the build before (fx-pagestamp says why).
sudo env ROOT=$R sh $R/usr/sbin/fx-pagestamp fx-$(date +%Y%m%d%H%M) || { [ -n "$FXTAG" ] && echo "NOTE: no page tag set, this LuCI's header differs" || { echo "STOP: the page tag could not be set"; exit 1; }; }
sudo mkfs.ubifs -m 4096 -e 253952 -c 1446 -x lzo -F -r $R -o $HOME/fx4200/owrt$FXTAG-rootfs.ubifs && ls -la $HOME/fx4200/owrt$FXTAG-rootfs.ubifs && cp $HOME/fx4200/owrt$FXTAG-rootfs.ubifs $W/build/
