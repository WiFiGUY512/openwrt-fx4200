#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# netifd's protocol "qrtr": cellular data on a modem inside the router's own chip, spoken to in QMI over QRTR.
# See /usr/sbin/fx-cell for what each step asks of the modem.
#
#   config interface 'cell'
#       option proto   'qrtr'
#       option device  'rmnet_data0'   # the network device it makes
#       option apn     'internet'      # left out: the carrier's own choice
#       option pdptype 'ipv4v6'        # or ipv4, ipv6; left out: both are asked for, and one is enough
#       option pincode '0000'          # only for a SIM that asks for one
#       option mtu     '1400'          # left out: what the modem says, or what is known to pass
#       option sourcefilter '0'        # only for a kernel without IPV6_SUBTREES, which refuses a route with a source
#       option metric  '20'            # and netifd's others: defaultroute, peerdns, ...
#
# A session belongs to the QMI client that started it, and over QRTR a client ends with the program that made it.
# So qmi-proxy keeps the clients, a holder keeps the proxy's line to the modem open, and the qmicli that started
# the session stays: netifd watches it, and takes the interface down when the session ends.
#
# A refusal is said once, by an error code, and not tried again here: a wrong PIN tried a few times locks the SIM.
# Whoever runs the interface tries again (Aeolus does; by hand: ifup).
#
# What the carrier gave is in /var/run/fx-cell/<interface>/settings, for whoever makes IPv4 over IPv6 (464XLAT) from it:
# ADDR DNS1 DNS2 (IPv4), ADDR6 LEN6 GW6 DNS61 DNS62 (IPv6) and MTU, which is less than the modem says where IPv4 travels
# inside IPv6. No ADDR: the carrier gave only IPv6.

[ -n "$INCLUDE_ONLY" ] || {
	. /lib/functions.sh
	. ../netifd-proto.sh
	init_proto "$@"
}

proto_qrtr_init_config() {
	available=1
	no_device=1
	proto_config_add_string "device:device"
	proto_config_add_string apn
	proto_config_add_string pincode
	proto_config_add_string pdptype
	proto_config_add_int mtu
	proto_config_add_boolean sourcefilter
	proto_config_add_defaults
}

# What fx-cell said is a word and a sentence. netifd keeps both: the word is the error's code, the sentence its data.
qrtr_refused() {	# interface "CODE why, in plain words"
	local code=${2%% *} says=${2#* }
	echo "$2"
	proto_notify_error "$1" "$code" "$says"
	proto_block_restart "$1"	# before the session's program ends, or netifd starts it all again
	/usr/sbin/fx-cell close "$1"
	return 1
}

proto_qrtr_setup() {
	local interface="$1" why cid4=- cid6=- run fam=46
	local device apn pincode pdptype mtu sourcefilter $PROTO_DEFAULT_OPTIONS
	json_get_vars device apn pincode pdptype mtu sourcefilter $PROTO_DEFAULT_OPTIONS
	[ -n "$device" ] || device=rmnet_data0
	run=/var/run/fx-cell/$interface
	case $pdptype in ipv4|ip) fam=4;; ipv6) fam=6;; esac

	/usr/sbin/fx-cell close "$interface"
	why=$(FXCELL_PIN="$pincode" /usr/sbin/fx-cell ready "$interface" "$apn") || { qrtr_refused "$interface" "${why:-NO_DEVICE fx-cell ended without a word}"; return 1; }
	why=$(/usr/sbin/fx-cell link "$device" $fam) || { qrtr_refused "$interface" "${why:-NO_DEVICE fx-cell ended without a word}"; return 1; }
	[ $fam = 6 ] || cid4=$(/usr/sbin/fx-cell bind "$interface" 4) || { qrtr_refused "$interface" "${cid4:-NO_DATA_PATH fx-cell ended without a word}"; return 1; }
	[ $fam = 4 ] || cid6=$(/usr/sbin/fx-cell bind "$interface" 6) || { qrtr_refused "$interface" "${cid6:-NO_DATA_PATH fx-cell ended without a word}"; return 1; }

	proto_run_command "$interface" /usr/sbin/fx-cell session "$interface" "$apn" "$cid4" "$cid6"
	why=$(/usr/sbin/fx-cell started "$interface" "$apn" "$cid4" "$cid6") || {
		qrtr_refused "$interface" "${why:-CALL_FAILED fx-cell ended without a word}"
		proto_kill_command "$interface"
		return 1
	}

	local ADDR DNS1 DNS2 ADDR6 LEN6 GW6 DNS61 DNS62 MTU
	. "$run/settings"
	ip link set dev "$device" mtu "${mtu:-${MTU:-1500}}" up
	proto_init_update "$device" 1
	proto_set_keep 0
	[ -n "$ADDR" ] && {
		proto_add_ipv4_address "$ADDR" 32
		proto_add_ipv4_route 0.0.0.0 0 "" "$ADDR"
	}
	[ -n "$ADDR6" ] && {
		# As OpenWrt's own qmi does it: the address alone here, and its prefix for the network behind (RFC 7278).
		proto_add_ipv6_address "$ADDR6" 128
		proto_add_ipv6_prefix "$ADDR6/$LEN6"
		# From this prefix only, as OpenWrt does it, so that another connection's addresses do not leave here.
		[ "$sourcefilter" = 0 ] && proto_add_ipv6_route "::" 0 || proto_add_ipv6_route "::" 0 "" "" "" "$ADDR6/$LEN6"
	}
	local d
	for d in $DNS1 $DNS2 $DNS61 $DNS62; do proto_add_dns_server "$d"; done
	proto_send_update "$interface"
}

proto_qrtr_teardown() {
	local interface="$1" up=
	[ -e "/var/run/fx-cell/$interface/settings" ] && up=1
	proto_kill_command "$interface"
	/usr/sbin/fx-cell close "$interface"
	# One that never came up has nothing to take back, and netifd refuses to hear of it.
	[ -n "$up" ] || return 0
	proto_init_update "*" 0
	proto_send_update "$interface"
}

[ -n "$INCLUDE_ONLY" ] || add_protocol qrtr
