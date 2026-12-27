#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# netifd's handler for the FX4200's radios on the open ath12k driver (wifi-device type "mac80211", OpenWrt's own name; "fxopen" = the same, the earlier name).
# It makes them an ordinary OpenWrt wireless device: "wifi", "wifi reload", LuCI's Save & Apply and
# "ubus call network.wireless status" work, and netifd restarts a radio whose hostapd dies.
# The work itself is fx-wifi-open's (up1 / down1 RADIO), which reads the same /etc/config/wireless.
# Every option fx-wifi-open uses is declared here: netifd restarts a radio only when a declared option changes.
. /lib/netifd/netifd-wireless.sh
init_wireless_driver "$@"

drv_fxopen_init_device_config() {
	config_add_string channel hwmode band htmode country caps_skip path
	config_add_int txpower he_bss_color beacon_int
	config_add_boolean be caps noscan
	config_add_array hostapd_options
}

drv_fxopen_init_iface_config() {
	config_add_string mode ssid encryption key ifname time_zone
	config_add_boolean hidden isolate sae disabled
	config_add_int ieee80211w sae_pwe
	config_add_array sae_password hostapd_bss_options
	# fx-wifi-open's table IFACE_OPTS (options handed to hostapd as they are)
	config_add_int maxassoc dtim_period max_inactivity time_advertisement
	config_add_boolean ieee80211k rrm_neighbor_report rrm_beacon_report ieee80211v bss_transition wnm_sleep_mode
	config_add_boolean proxy_arp multicast_to_unicast_all disassoc_low_ack skip_inactivity_poll uapsd rnr
	# fast roaming, the address list, and the bridge port's switch
	config_add_string nasid mobility_domain r1_key_holder macfilter
	config_add_boolean ieee80211r ft_over_ds ft_psk_generate_local pmk_r1_push multicast_to_unicast
	config_add_int reassociation_deadline r0_key_lifetime
	config_add_array r0kh r1kh maclist
}

# Interface names are fx-wifi-open's rule: the name given, else ath<radio> for the first network and
# ath<radio><n> for the others, in the order of the settings file.
fxopen_name() {
	json_select config; json_get_var ifname ifname; json_select ..
	[ -n "$ifname" ] || { [ $FX_N = 0 ] && ifname=ath$FX_R || ifname=ath$FX_R$FX_N; }
	FX_N=$((FX_N + 1))
}
fxopen_vif() {
	local name="$1" ifname
	fxopen_name
	[ -d /sys/class/net/$ifname ] && wireless_add_vif "$name" "$ifname"
}
# Before the radio starts: the bridge netifd itself has for each network (it knows its own networks best: a
# bridge, or the bridge under a bridge VLAN), noted for fx-wifi-open, which writes hostapd's "bridge" line.
# Nothing noted = netifd has no bridge for it (a routed network, or a bridge made outside netifd).
fxopen_bridge() {
	local ifname
	fxopen_name
	[ -n "$network_bridge" ] && echo "$ifname $network_bridge" >> /var/run/fx-wifi/$FX_DEV.bridges
}

drv_fxopen_setup() {
	local dev="$1" out pid
	FX_DEV=$dev; FX_R=$(echo "$dev" | tr -dc 0-9); FX_R=${FX_R:-0}; FX_N=0
	mkdir -p /var/run/fx-wifi; chmod 700 /var/run/fx-wifi; : > /var/run/fx-wifi/$dev.bridges
	for_each_interface "ap" fxopen_bridge
	out=$(/usr/sbin/fx-wifi-open up1 "$dev" 2>&1 </dev/null); rc=$?
	case $rc in
	0) ;;
	2) wireless_set_up; return;;	# no enabled network on this radio: nothing to run, and no error
	*) logger -t fx-wifi "$dev: ${out:-could not start}"; wireless_setup_failed "FX_WIFI_START"; return;;
	esac
	pid=$(cat /var/run/fx-wifi/$dev.pid 2>/dev/null)
	# the program netifd watches is the one that really runs (fx-wifi-open picks among several hostapd builds)
	[ -n "$pid" ] && wireless_add_process "$pid" "$(readlink /proc/$pid/exe)" 1
	FX_N=0
	for_each_interface "ap" fxopen_vif
	wireless_set_up
}

drv_fxopen_teardown() {
	/usr/sbin/fx-wifi-open down1 "$1" >/dev/null 2>&1 </dev/null
}

# netifd asks for these too; nothing to declare or tidy here.
drv_fxopen_cleanup() { :; }
drv_fxopen_init_vlan_config() { :; }
drv_fxopen_init_station_config() { :; }

# The same handler under OpenWrt's own type name (mac80211.sh sets FX_DRV=mac80211 and reads this file).
[ -n "$FX_DRV" ] && [ "$FX_DRV" != fxopen ] && for f in init_device_config init_iface_config setup teardown cleanup init_vlan_config init_station_config; do
	eval "drv_${FX_DRV}_$f() { drv_fxopen_$f \"\$@\"; }"
done
add_driver ${FX_DRV:-fxopen}
