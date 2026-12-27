# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# Runs inside the lab's virtual router (see run.sh). Each case: a settings file, "check", "conf", and what must
# and must not be in the hostapd files.
T=/tmp/fxw; X=$T/fx-wifi-open; bad=0
say() { [ "$1" = ok ] || bad=$((bad+1)); echo "$([ "$1" = ok ] && echo "ok   " || echo "FAIL ") $2"; }
mk() { C=$T/$1; mkdir -p $C/conf $C/run; cat > $C/conf/wireless; }
run() {	# case -> $OUT (check's lines), $RC, files in $C/run
	C=$T/$1; OUT=$(FX_CONF=$C/conf FX_RUN=$C/run $X check 2>&1); RC=$?
	FX_CONF=$C/conf FX_RUN=$C/run $X conf >/dev/null 2>$C/conf.err
}
has() { grep -qxF -- "$2" $C/run/$1 && say ok "$3" || say no "$3 (missing in $1: $2)"; }
hasnot() { grep -qF -- "$2" $C/run/$1 2>/dev/null && say no "$3 (found in $1: $2)" || say ok "$3"; }
says() { echo "$OUT" | grep -qF -- "$1" && say ok "check says: $1" || say no "check does not say: $1"; }
bss() { sed -n "/^\(interface\|bss\)=$2\$/,/^bss=/p" $C/run/$1; }	# one network's part of a radio's file

RADIOS="config wifi-device 'radio0'
	option type 'mac80211'
	option path 'soc/pci'
	option band '2g'
	option hwmode '11g'
	option channel '6'
	option reconf '0'
config wifi-device 'radio1'
	option type 'mac80211'
	option path 'soc/pci'
	option band '5g'
	option hwmode '11a'
	option channel '149'
	option htmode 'HT40'
	option reconf '0'"

# 1. settings shaped like the unit's own today: nothing to say, and the same files as the former script wrote
mk plain <<E
$RADIOS
config wifi-iface 'default_radio0'
	option device 'radio0'
	option mode 'ap'
	option network 'lan'
	option ssid 'Lab Net'
	option encryption 'psk2+ccmp'
	option key 'lab-password-1'
	option sae '1'
	list sae_password 'lab-password-1'
	option sae_pwe '2'
	option ieee80211w '1'
	option ieee80211k '1'
	option bss_transition '1'
	option ifname 'ath0'
	option disabled '0'
config wifi-iface 'default_radio1'
	option device 'radio1'
	option mode 'ap'
	option network 'lan'
	option ssid 'Lab Net'
	option encryption 'psk2+ccmp'
	option key 'lab-password-1'
	option sae '1'
	list sae_password 'lab-password-1'
	option sae_pwe '2'
	option ieee80211w '1'
	option ifname 'ath1'
config wifi-iface 'fxw1'
	option device 'radio0'
	option mode 'ap'
	option network 'iot'
	option ssid 'Lab IoT'
	option encryption 'psk2+ccmp'
	option key 'lab-iot-pw'
	option ifname 'ath01'
	option disabled '0'
E
run plain
[ $RC = 0 ] && [ -z "$OUT" ] && say ok "plain settings: check has nothing to say, exit 0" || say no "plain settings: exit $RC: $OUT"
has radio0.conf "wpa_key_mgmt=WPA-PSK SAE" "plain: WPA2+WPA3 from the older 'sae 1'"
has radio0.conf "sae_password=lab-password-1" "plain: the WPA3 password"
if [ -x $X.old ] && [ ! -e /etc/config/wireless ]; then
	cp $C/conf/wireless /etc/config/wireless; rm -rf /var/run/fx-wifi; $X.old conf >/dev/null 2>&1; rm -f /etc/config/wireless
	d=0; for f in radio0.conf radio1.conf; do sed "s|/var/run/fx-wifi|$C/run|" /var/run/fx-wifi/$f | cmp -s - $C/run/$f || { d=1; sed "s|/var/run/fx-wifi|$C/run|" /var/run/fx-wifi/$f > $T/old.$f; }; done
	rm -rf /var/run/fx-wifi
	[ $d = 0 ] && say ok "plain: byte for byte the files the former script wrote" || say no "plain: differs from the former script's files (see $T/old.*)"
else echo "SKIP  comparison with the former script (none given, or the lab has a wireless file of its own)"; fi

# 2. the household's two networks as its access points have them
mk house <<E
config wifi-device 'radio0'
	option type 'mac80211'
	option band '2g'
	option channel '1'
	list channels '1'
	list channels '6'
	list channels '11'
	option htmode 'HE20'
	option beacon_int '100'
	option country 'US'
config wifi-device 'radio1'
	option type 'mac80211'
	option band '5g'
	option channel '36'
	option channels '36 40 44 48 149'
	option htmode 'HE80'
	option beacon_int '100'
	option noscan '1'
	option acs_exclude_dfs '1'
	option country 'US'
config wifi-iface 'main0'
	option device 'radio0'
	option network 'lan'
	option ssid 'House'
	option encryption 'sae-mixed'
	option key 'house-password'
	option ieee80211r '1'
	option ft_over_ds '0'
	option ft_psk_generate_local '1'
	option nasid 'fx4200-2g'
	option ieee80211k '1'
	option bss_transition '1'
	option rnr '1'
	option multicast_to_unicast '1'
	list hostapd_bss_options 'rxkh_file=$T/house/run/rxkh'
	list hostapd_bss_options 'ft_r0_key_lifetime=1209600'
	list hostapd_bss_options 'r0kh=02:00:00:00:00:20 ap-two 000102030405060708090a0b0c0d0e0f000102030405060708090a0b0c0d0e0f'
config wifi-iface 'main1'
	option device 'radio1'
	option network 'lan'
	option ssid 'House'
	option encryption 'sae-mixed'
	option key 'house-password'
	option ieee80211r '1'
	option ft_over_ds '0'
	option ft_psk_generate_local '1'
	option ieee80211k '1'
	option bss_transition '1'
	option rnr '1'
	option multicast_to_unicast '1'
config wifi-iface 'iot0'
	option device 'radio0'
	option network 'iot'
	option ssid 'House IoT'
	option encryption 'psk2'
	option key 'iot-password'
	option ieee80211k '1'
	option bss_transition '1'
	option rnr '1'
	option multicast_to_unicast '1'
E
mkdir -p $T/house/run; echo "r0kh=02:00:00:00:00:10 ap-one 000102030405060708090a0b0c0d0e0f000102030405060708090a0b0c0d0e0f" > $T/house/run/rxkh
echo "r1kh=02:00:00:00:00:10 02:00:00:00:00:10 000102030405060708090a0b0c0d0e0f000102030405060708090a0b0c0d0e0f" >> $T/house/run/rxkh
run house
[ $RC = 0 ] && [ -z "$OUT" ] && say ok "house: every option is known, exit 0" || say no "house: exit $RC: $OUT"
has radio0.conf "wpa_key_mgmt=WPA-PSK SAE FT-PSK FT-SAE" "house: fast roaming joins the key kinds"
has radio0.conf "nas_identifier=fx4200-2g" "house: the name given"
has radio0.conf "mobility_domain=$(echo House | md5sum | head -c 4)" "house: OpenWrt's default roaming domain for this name"
has radio0.conf "ft_psk_generate_local=1" "house: local key making"
has radio0.conf "ft_over_ds=0" "house: over the air"
has radio0.conf "reassociation_deadline=20000" "house: the deadline of OpenWrt's present scripts"
[ "$(grep -c "^multicast_to_unicast=1$" $C/run/radio0.conf)" = 2 ] && say ok "house: hostapd's own multicast setting on both networks of the radio" || say no "house: hostapd's multicast lines: $(grep -c "^multicast_to_unicast=1$" $C/run/radio0.conf)"
has radio0.conf "rnr=1" "house: neighbour report in beacons"
has radio0.conf "beacon_int=100" "house: beacon interval"
has radio1.conf "noscan=1" "house: noscan on 5 GHz"
has radio1.conf "channel=36" "house: the fixed channel"
bss radio1.conf ath1 | grep -q "^nas_identifier=02[0-9a-f]\{10\}$" && say ok "house: no name given = the address without colons" || say no "house: default nas_identifier ($(bss radio1.conf ath1 | grep nas_identifier))"
[ "$(bss radio0.conf ath01 | grep -c 'FT-\|mobility_domain\|nas_identifier')" = 0 ] && say ok "house: the IoT network has no fast roaming lines" || say no "house: fast roaming lines in the IoT network"
bss radio0.conf ath01 | grep -qx "wpa_key_mgmt=WPA-PSK" && say ok "house: the IoT network is WPA2" || say no "house: IoT key kind"
[ "$(grep -n "^mobility_domain=\|^rxkh_file=\|^ft_r0_key_lifetime=" $C/run/radio0.conf | cut -d: -f2 | cut -d= -f1 | tr '\n' ' ')" = "mobility_domain rxkh_file ft_r0_key_lifetime " ] && say ok "house: the lines given by hand come last, in the order given" || say no "house: order of the lines given by hand"
has radio0.conf "r0kh=02:00:00:00:00:20 ap-two 000102030405060708090a0b0c0d0e0f000102030405060708090a0b0c0d0e0f" "house: a line given by hand that holds spaces is written as it was set"
[ "$(cat $C/run/radio0.ports | tr '\n' ';')" = "ath0 1;ath01 1;" ] && say ok "house: the bridge port switch is noted for both networks" || say no "house: ports file: $(cat $C/run/radio0.ports | tr '\n' ';')"
mkdir -p $T/sys/class/net/ath0/brport $T/sys/class/net/ath01/brport; echo 0 > $T/sys/class/net/ath0/brport/multicast_to_unicast; echo 0 > $T/sys/class/net/ath01/brport/multicast_to_unicast
FX_SYS=$T/sys FX_CONF=$C/conf FX_RUN=$C/run $X ports radio0
[ "$(cat $T/sys/class/net/ath0/brport/multicast_to_unicast $T/sys/class/net/ath01/brport/multicast_to_unicast | tr '\n' ' ')" = "1 1 " ] && say ok "house: 'ports' writes the switch (a stand-in for /sys)" || say no "house: ports did not write"

# 3. what must be refused or named
mk refuse <<E
config wifi-device 'radio0'
	option type 'mac80211'
	option band '2g'
	option channel 'auto'
	option cell_density '0'
config wifi-device 'radio1'
	option type 'mac80211'
	option band '5g'
	option channel '36'
	option htmode 'EHT320'
config wifi-iface 'good'
	option device 'radio0'
	option ssid 'Good'
	option encryption 'psk2+tkip+ccmp'
	option key 'good-password'
	option okc '1'
config wifi-iface 'ent'
	option device 'radio0'
	option ssid 'Enterprise'
	option encryption 'wpa2'
	option key 'radius-secret'
	option auth_server '192.0.2.1'
config wifi-iface 'owe'
	option device 'radio1'
	option ssid 'Open Enhanced'
	option encryption 'owe'
config wifi-iface 'short'
	option device 'radio1'
	option ssid 'Short'
	option encryption 'psk2'
	option key 'short'
config wifi-iface 'client'
	option device 'radio1'
	option mode 'sta'
	option ssid 'Uplink'
	option encryption 'psk2'
	option key 'uplink-password'
config wifi-iface 'lost'
	option device 'radio7'
	option ssid 'Lost'
	option encryption 'none'
config wifi-iface 'off'
	option device 'radio1'
	option ssid 'Off'
	option encryption 'wpa3'
	option disabled '1'
config wifi-iface 'open'
	option device 'radio1'
	option ssid 'Open'
	option encryption 'none'
	option ieee80211r '1'
	option macfilter 'sometimes'
E
run refuse
[ $RC = 2 ] && say ok "refuse: exit 2" || say no "refuse: exit $RC"
says "refused: ent: encryption 'wpa2'"
says "refused: owe: encryption 'owe'"
says "refused: short: key: a password of 8 to 63 characters is needed (this one has 5)"
says "refused: client: mode 'sta'"
says "refused: lost: its radio 'radio7' is not in the settings"
says "ignored: radio0.channel:"
says "ignored: radio0.cell_density: not an option this script knows"
says "ignored: radio1.htmode: a width of 320 MHz"
says "ignored: good.okc: not an option this script knows"
says "ignored: good.encryption: the cipher 'tkip'"
says "ignored: ent.auth_server: not an option this script knows"
says "ignored: open.ieee80211r:"
says "ignored: open.macfilter:"
echo "$OUT" | grep -q "off" && say no "refuse: a network that is switched off is judged" || say ok "refuse: a network that is switched off is not judged"
hasnot radio0.conf "ssid=Enterprise" "refuse: the enterprise network is not in the file (it used to come up as WPA2 with a password)"
has radio0.conf "ssid=Good" "refuse: the good network beside it is"
hasnot radio1.conf "ssid=Open Enhanced" "refuse: the OWE network is not in the file"
hasnot radio1.conf "ssid=Short" "refuse: the network with a short password is not in the file"
hasnot radio1.conf "ssid=Uplink" "refuse: the client-mode section is not in the file"
has radio1.conf "ssid=Open" "refuse: the open network is"
hasnot radio1.conf "mobility_domain" "refuse: no fast roaming lines on the open network"
[ "$(grep -c '^interface=\|^bss=' $C/run/radio1.conf)" = 1 ] && say ok "refuse: one network on that radio, the first one that can be made" || say no "refuse: networks on radio1: $(grep '^interface=\|^bss=' $C/run/radio1.conf | tr '\n' ' ')"
grep -q "refused: ent" $C/conf.err && say ok "refuse: 'conf' names the same on its error output" || say no "refuse: conf's error output: $(head -2 $C/conf.err)"

# 4. only something ignored: exit 1
mk ignore <<E
config wifi-device 'radio0'
	option type 'mac80211'
	option band '2g'
	option channel '11'
	option legacy_rates '1'
config wifi-iface 'n'
	option device 'radio0'
	option ssid 'N'
	option encryption 'sae'
	option key 'wpa3-password'
E
run ignore
[ $RC = 1 ] && [ "$OUT" = "ignored: radio0.legacy_rates: not an option this script knows" ] && say ok "ignore: exit 1 and the one line" || say no "ignore: exit $RC: $OUT"

# 5. the rest: address list, key holders made from the password, WPA3 passwords as a list, sae_pwe read
mk rest <<E
config wifi-device 'radio0'
	option type 'mac80211'
	option band '2g'
	option channel '11'
config wifi-iface 'a'
	option device 'radio0'
	option ssid 'A'
	option encryption 'sae'
	list sae_password 'first password'
	list sae_password 'second & last'
	option sae_pwe '1'
	option macfilter 'allow'
	list maclist '02:00:00:00:00:01'
	list maclist '02:00:00:00:00:02'
config wifi-iface 'b'
	option device 'radio0'
	option ssid 'B'
	option encryption 'psk2'
	option key 'roaming-password'
	option ieee80211r '1'
	option ft_psk_generate_local '0'
	option mobility_domain 'abcd'
	option reassociation_deadline '5000'
	option macfilter 'deny'
	option maclist '02:00:00:00:00:03 02:00:00:00:00:04'
config wifi-iface 'c'
	option device 'radio0'
	option ssid 'C'
	option encryption 'psk-mixed'
	option key 'old-and-new-pw'
E
run rest
[ $RC = 0 ] && say ok "rest: exit 0" || say no "rest: exit $RC: $OUT"
has radio0.conf "sae_password=first password" "rest: first WPA3 password of the list"
has radio0.conf "sae_password=second & last" "rest: second one, with its '&'"
has radio0.conf "sae_pwe=1" "rest: sae_pwe as set"
has radio0.conf "macaddr_acl=1" "rest: allow list"
has radio0.conf "accept_mac_file=$C/run/ath0.maclist" "rest: its file is named"
[ "$(cat $C/run/ath0.maclist | tr '\n' ' ')" = "02:00:00:00:00:01 02:00:00:00:00:02 " ] && say ok "rest: the allow file holds the two addresses" || say no "rest: allow file"
has radio0.conf "deny_mac_file=$C/run/ath01.maclist" "rest: deny list"
[ "$(cat $C/run/ath01.maclist | tr '\n' ' ')" = "02:00:00:00:00:03 02:00:00:00:00:04 " ] && say ok "rest: the deny file, from addresses in one option" || say no "rest: deny file"
k=$(printf %s "abcd/roaming-password" | md5sum | cut -d' ' -f1)
has radio0.conf "r0kh=ff:ff:ff:ff:ff:ff * $k" "rest: OpenWrt's key holder made from the roaming domain and the password"
has radio0.conf "r1kh=00:00:00:00:00:00 00:00:00:00:00:00 $k" "rest: and the second one"
has radio0.conf "pmk_r1_push=0" "rest: OpenWrt's default beside them"
hasnot radio0.conf "multicast_to_unicast" "rest: no multicast setting where none is asked"
has radio0.conf "wpa_key_mgmt=WPA-PSK FT-PSK" "rest: WPA2 with fast roaming"
has radio0.conf "reassociation_deadline=5000" "rest: the deadline as set"
has radio0.conf "wpa=3" "rest: the old WPA beside WPA2 where asked"
[ "$(ls -l $C/run/radio0.conf | cut -c1-10)" = "-rw-------" ] && say ok "rest: the file with the passwords is readable by root only" || say no "rest: file mode $(ls -l $C/run/radio0.conf | cut -c1-10)"

# 6. no settings at all
mkdir -p $T/none/conf $T/none/run; OUT=$(FX_CONF=$T/none/conf FX_RUN=$T/none/run $X check 2>&1); RC=$?
[ $RC = 2 ] && say ok "no settings file: exit 2 ($OUT)" || say no "no settings file: exit $RC: $OUT"
echo "settings checks: $([ $bad = 0 ] && echo "all passed" || echo "$bad FAILED")"
exit $bad
