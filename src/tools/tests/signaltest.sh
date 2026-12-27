# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# signaltest.sh: fx-signal against made-up readings and times, in /tmp, on the router's own shell. Touches nothing real.
# How to run, on the router: cp /usr/sbin/fx-signal /tmp/st-fx-signal; sh signaltest.sh   (BusyBox ash, jsonfilter and date -d are needed)
T=/tmp/st; rm -rf $T; mkdir -p $T/run
U=/tmp/st-fx-signal
export FXSIGNAL_KEEP=$T/hours FXSIGNAL_RUN=$T/run FXSIGNAL_RADIO="cat $T/json"
bad=0; ok() { if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: wanted [$3] got [$2]"; bad=1; fi; }
say() { echo "{\"registered\":true,\"carriers\":[{\"tech\":\"5G\",\"band\":\"$1\",\"channel\":501390,\"width_mhz\":100.0,\"cell\":77,\"tower\":1234,\"rsrp\":$2,\"rsrq\":-10.7,\"sinr\":$3}],\"also\":[{\"channel\":1},{\"channel\":2}]}" > $T/json; }
at() { export FXSIGNAL_NOW="2026-12-26 $1"; }
at 10:01:00; say n41 -84.1 31.5; sh $U tick
ok "one reading, nothing of the cell in it" "$(cut -d' ' -f2- $T/run/log)" "2026-12-26-10 5G n41 100.0 -84.1 -10.7 31.5 2"
at 10:02:00; say n41 -90 20; sh $U tick
at 10:03:00; echo '{"registered":false,"carriers":[],"also":[]}' > $T/json; sh $U tick
ok "no carrier is a gap" "$(tail -n 1 $T/run/log | cut -d' ' -f3-)" "- - - - - - 0"
at 10:04:00; echo 'fx-radio: the modem does not answer' > $T/json; sh $U tick
ok "a tool that fails is a gap" "$(tail -n 1 $T/run/log | cut -d' ' -f3-)" "- - - - - - 0"
at 10:05:00; say n71 -100.5 5; sh $U tick
ok "no hour line before the hour changed" "$(cat $T/hours 2>/dev/null)" ""
at 11:00:10; say n41 -80 30; sh $U tick
ok "the hour that ended is one line" "$(cat $T/hours)" "2026-12-26-10 3 2 -91.5 -100.5 -84.1 18.8 5.0 31.5 n41"
at 11:01:00; sh $U tick
ok "one line an hour" "$(wc -l < $T/hours | tr -d ' ')" "1"
at 11:02:00; echo '{"carriers":[{"tech":"5G","band":"n41;reboot","width_mhz":"1e9","rsrp":"-8-4","rsrq":"$(id)","sinr":"1.2.3"}]}' > $T/json; sh $U tick
ok "what is not a figure or a plain word is not kept" "$(tail -n 1 $T/run/log | cut -d' ' -f3-)" "5G - - - - - 0"
ok "show: one JSON object, the readings in order" "$(sh $U show 180 | jsonfilter -e '@.minutes[0][3]') $(sh $U show 180 | jsonfilter -e '@.minutes[4][1]') $(sh $U show | jsonfilter -e '@.minutes[*][0]' | wc -l | tr -d ' ')" "-84.1 n71 8"
ok "show: a gap is null" "$(sh $U show 180 | jsonfilter -e '@.minutes[2][3]')" ""
ok "show: the keeper counts as running" "$(sh $U show | jsonfilter -e '@.keeper')" "true"
ok "show: only the minutes asked for" "$(sh $U show 2 | jsonfilter -e '@.minutes[*][0]' | wc -l | tr -d ' ')" "2"
ok "show: a count that is no number" "$(sh $U show '2;id' | jsonfilter -e '@.minutes[*][0]' | wc -l | tr -d ' ')" "8"
ok "show hours" "$(sh $U show hours | jsonfilter -e '@.hours[0][0]') $(sh $U show hours | jsonfilter -e '@.hours[0][3]') $(sh $U show hours | jsonfilter -e '@.hours[0][9]')" "2026-12-26-10 -91.5 n41"
at 11:20:00; ok "show: the keeper counts as stopped after 3 missed readings" "$(sh $U show | jsonfilter -e '@.keeper')" "false"
at 13:00:00; say n41 -85 25; sh $U tick
ok "an hour with one bad reading and good ones" "$(sed -n 2p $T/hours)" "2026-12-26-11 2 1 -80.0 -80.0 -80.0 30.0 30.0 30.0 n41"
at 13:30:00; echo '{"carriers":[]}' > $T/json; sh $U tick; at 14:00:00; sh $U tick; at 15:00:00; sh $U tick
ok "an hour of gaps only" "$(sed -n 4p $T/hours)" "2026-12-26-14 0 1 - - - - - - -"
ok "show hours: a gap hour is nulls" "$(sh $U show hours | grep -o '\["2026-12-26-14",0,1,null,null,null,null,null,null,"-"\]' | wc -l | tr -d ' ')" "1"
at 09:00:00; say n41 -85 25; sh $U tick
ok "a clock set back starts the minutes anew" "$(wc -l < $T/run/log | tr -d ' ')" "1"
ok "a clock set back: the hour it was in is not kept (its times cannot be trusted)" "$(wc -l < $T/hours | tr -d ' ')" "4"
echo "junk" >> $T/hours; echo "2026-12-26-16 1 0 \$(id) 1 1 1 1 1 n41" >> $T/hours
ok "show hours: lines that are not hours are left out" "$(sh $U show hours | jsonfilter -e '@.hours[*][0]' | wc -l | tr -d ' ')" "4"
# many minutes: the log is cut at a day
i=0; : > $T/run/log; while [ $i -lt 1600 ]; do echo "$((1798275600 + i * 60)) 2026-12-26-09 5G n41 100.0 -84.1 -10.7 31.5 2" >> $T/run/log; i=$((i + 1)); done
export FXSIGNAL_NOW="2026-12-28 00:00:00"; sh $U tick
ok "the minutes are cut at a day" "$(wc -l < $T/run/log | tr -d ' ')" "1440"
export FXSIGNAL_NOW="1970-01-01 00:10:00"; sh $U tick; ok "no reading while the clock is not set" "$(wc -l < $T/run/log | tr -d ' ')" "1440"
ls /root | grep -c . | sed 's/^/files in the home folder: /'
[ $bad = 0 ] && echo "ALL PASS" || echo "SOME FAILED"
rm -rf $T $U
