# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# /lib/fx/time.sh: a GPS receiver as a time source, by its place among the "NTP server candidates".
#
# /etc/init.d/sysntpd sources this. Nothing changes until the word "gps" stands in the list of candidates
# (System > System > Time Synchronization, or "list server 'gps'" under "config timeserver 'ntp'" in
# /etc/config/system). Then chronyd keeps the time in BusyBox ntpd's place, because ntpd can follow servers only:
#   - the first candidate in the list is the one preferred; the others check it and stand in for it,
#   - a source that disagrees with most of the others is left out, GPS included, so a receiver with a wrong
#     second count cannot move the clock while servers are reachable,
#   - the clock is stepped only at the start (the first three updates), afterwards only slewed,
#   - with "Provide NTP server" on, chronyd answers on the same interfaces ntpd did.
# The receiver's time comes from /usr/sbin/fx-loc, which listens all the time then and keeps the GPS page's file.
#
# Options beside the usual ones in "config timeserver 'ntp'":
#   option gps_offset_ms '0'    added to each GPS reading, for a receiver known to report late (ms, may be negative)
#   option gps_nmea_port ''     a UDP port on this router (127.0.0.1) that gets the receiver's NMEA sentences, for gpsd
#                               and the like. Empty: none are sent. They say where the router is.

FX_CHRONYD=/usr/sbin/chronyd
FX_TIME_CONF=/var/etc/fx-chrony.conf
# A directory of our own: chronyd refuses its command socket in one that another user owns, and the chrony
# package's own start script leaves /var/run/chrony behind under its user.
FX_TIME_RUN=/var/run/fx-time
FX_GPS_SOCK=$FX_TIME_RUN/fx-gps.sock
FX_GPS_FILE=/var/run/fx-gps.json

# fx_time_wanted: "gps" is among the candidates and what it needs is there.
fx_time_wanted() {
	case " $server " in *" gps "*) ;; *) return 1;; esac
	[ -x "$FX_CHRONYD" ] || { logger -t fx-time "gps is a time candidate, but $FX_CHRONYD is not installed: ntpd keeps the time, without GPS"; return 1; }
	[ -x /usr/sbin/fx-loc ] || { logger -t fx-time "gps is a time candidate, but /usr/sbin/fx-loc is not there: ntpd keeps the time, without GPS"; return 1; }
}

# fx_time_conf: chronyd's settings from the candidates, on stdout.
fx_time_conf() {
	local peer prefer first=1 late ifname
	late=$(uci -q get system.ntp.gps_offset_ms)
	case $late in ''|*[!0-9.-]*) late=0;; esac
	echo "# Made by /lib/fx/time.sh from /etc/config/system at each start. Changes here are lost."
	for peer in $server; do
		prefer=; [ $first = 1 ] && prefer=" prefer"; first=0
		if [ "$peer" = gps ]; then
			echo "refclock SOCK $FX_GPS_SOCK refid GPS poll 4 filter 16 precision 1e-4 offset $(awk -v l="$late" 'BEGIN { printf "%.6f", l / 1000 }')$prefer"
		else
			echo "server $peer iburst$prefer"
		fi
	done
	echo "makestep 1.0 3"
	echo "driftfile $FX_TIME_RUN/drift"
	echo "logchange 0.5"
	echo "noclientlog"
	echo "cmdport 0"
	echo "bindcmdaddress $FX_TIME_RUN/chronyd.sock"
	echo "pidfile $FX_TIME_RUN/chronyd.pid"
	if [ "$enable_server" = 1 ]; then
		echo "allow"
		echo "allow ::/0"
		[ -n "$interface" ] && {
			network_get_device ifname "$interface" || ifname=$interface
			echo "binddevice $ifname"
		}
	else
		echo "port 0"
	fi
}

# fx_time_start: start chronyd and the GPS listener as instances of sysntpd. 1 when this is not for us: ntpd
# then starts as always, and never hears of "gps", which it would take for a server's name.
fx_time_start() {
	local peer rest=
	fx_time_wanted || {
		for peer in $server; do [ "$peer" = gps ] || rest="$rest $peer"; done
		server=${rest# }
		# gps was the only candidate and nothing is to be served: there is nothing for ntpd to do either
		[ -z "$server" ] && [ "$enable_server" != 1 ] && return 0
		return 1
	}
	# The chrony package's own service would be a second daemon steering the same clock, and an upgrade of the package
	# can switch it back on.
	[ -x /etc/init.d/chronyd ] && {
		/etc/init.d/chronyd enabled && { /etc/init.d/chronyd disable; logger -t fx-time "the chrony package's own service was on: switched off, GPS time runs chronyd itself"; }
		/etc/init.d/chronyd stop 2>/dev/null
	}
	# chronyd gives up root for its own user where the package made one; it keeps the right to set the clock.
	local as=root nmea
	grep -q '^chrony:' /etc/passwd && as=chrony
	mkdir -p /var/etc "$FX_TIME_RUN" && chown "$as:$(id -gn "$as")" "$FX_TIME_RUN" && chmod 750 "$FX_TIME_RUN"
	fx_time_conf > "$FX_TIME_CONF"

	procd_open_instance chronyd
	procd_set_param command "$FX_CHRONYD" -n -u "$as" -f "$FX_TIME_CONF"
	procd_set_param file "$FX_TIME_CONF"
	procd_set_param respawn 3600 5 0	# started again however often it ends: a router must not be left without a time daemon
	procd_close_instance

	# One listener only: the receiver started anew once while two were listening.
	procd_open_instance gps
	procd_set_param command /usr/sbin/fx-loc feed "$FX_GPS_SOCK" "$FX_GPS_FILE"
	nmea=$(uci -q get system.ntp.gps_nmea_port)
	case "$nmea" in ''|*[!0-9]*) ;; *) procd_set_param env FXLOC_NMEA_UDP="$nmea" ;; esac
	procd_set_param respawn 3600 10 0
	procd_close_instance

	# What waits for a clock that is right (dnsmasq's DNSSEC, for one) is told as ntpd would tell it.
	[ -x "$HOTPLUG_SCRIPT" ] && [ -x /usr/bin/chronyc ] && {
		procd_open_instance told
		# The shell takes the waiting chronyc with it when procd ends this instance: left alone it would go on asking for an hour.
		procd_set_param command /bin/sh -c "trap 'kill \$c 2>/dev/null; exit 0' TERM INT; /usr/bin/chronyc -h $FX_TIME_RUN/chronyd.sock waitsync 360 0.5 >/dev/null 2>&1 & c=\$!; wait \$c && stratum=2 $HOTPLUG_SCRIPT stratum"
		procd_close_instance
	}
	logger -t fx-time "chronyd keeps the time: $(echo $server | tr ' ' ',') (the first is preferred)"
	return 0
}
