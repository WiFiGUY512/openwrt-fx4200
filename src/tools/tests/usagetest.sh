# SPDX-License-Identifier: GPL-2.0-only
# Copyright (C) 2026 Christopher Griffin
# usagetest.sh: fx-usage against made-up counters and dates, in /tmp, on the router's own shell. Touches nothing real.
# How to run, on the router: cp /usr/sbin/fx-usage /tmp/ut-fx-usage; sh usagetest.sh   (BusyBox ash, jsonfilter and date -d are needed)
T=/tmp/ut; rm -rf $T; mkdir -p $T/net/cell0/statistics $T/run
U=/tmp/ut-fx-usage
export FXUSAGE_KEEP=$T/usage FXUSAGE_CONF=$T/usage.conf FXUSAGE_RUN=$T/run FXUSAGE_NET=$T/net FXUSAGE_DEV=cell0
set_c() { echo $1 > $T/net/cell0/statistics/rx_bytes; echo $2 > $T/net/cell0/statistics/tx_bytes; }
bad=0; ok() { if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: wanted [$3] got [$2]"; bad=1; fi; }
export FXUSAGE_NOW="2026-12-26 10:01:00"
set_c 1000 100; sh $U tick; ok "first count takes all since the device came up" "$(cat $T/run/day)" "2026-12-26 1000 100"
ok "first count is written to flash" "$(cat $T/usage)" "2026-12-26 1000 100"
set_c 5000 300; sh $U tick; ok "a step is added" "$(cat $T/run/day)" "2026-12-26 5000 300"
ok "no second flash write in the same hour" "$(cat $T/usage)" "2026-12-26 1000 100"
set_c 200 50; sh $U tick; ok "a counter that starts anew counts whole" "$(cat $T/run/day)" "2026-12-26 5200 350"
set_c 300 60; ok "show adds the live step" "$(sh $U show | grep -o '"date":"2026-12-26","rx":[0-9]*,"tx":[0-9]*')" '"date":"2026-12-26","rx":5300,"tx":360'
ok "show writes nothing" "$(cat $T/run/day) / $(cat $T/run/last)" "2026-12-26 5200 350 / cell0 200 50"
export FXUSAGE_NOW="2026-12-26 11:00:30"
sh $U tick; ok "the hour changed: flash has the running day" "$(cat $T/usage)" "2026-12-26 5300 360"
export FXUSAGE_NOW="2026-12-27 00:02:00"
set_c 1300 70; sh $U tick; ok "the day changed: old day kept as it stood, step to the new day" "$(tr '\n' ';' < $T/usage)" "2026-12-26 5300 360;2026-12-27 1000 10;"
rm -rf $T/run; mkdir $T/run; set_c 400 20
sh $U tick; ok "after a restart of the router: flash's day plus the new count" "$(cat $T/run/day)" "2026-12-27 1400 30"
export FXUSAGE_NOW="2026-12-27 00:40:00"
set_c 9000000000 4000000000; sh $U tick; ok "large counts" "$(cat $T/run/day)" "2026-12-27 9000001000 4000000010"
echo "junk line" >> $T/usage; echo "2026-13-99 x y" >> $T/usage
sh $U flush; ok "lines that are not days are dropped at the next write" "$(grep -c -v '^[0-9-]* [0-9]* [0-9]*$' $T/usage)" "0"
ok "two days kept" "$(wc -l < $T/usage | tr -d ' ')" "2"
ok "show is one JSON object" "$(sh $U show | jsonfilter -e '@.days[1].rx' 2>&1)" "9000001000"
ok "cycle default" "$(sh $U show | jsonfilter -e '@.cycle_day')" "1"
sh $U set cycle 17 >/dev/null; sh $U set limit 100 >/dev/null; ok "settings kept" "$(sh $U show | jsonfilter -e '@.cycle_day') $(sh $U show | jsonfilter -e '@.limit_gb')" "17 100"
sh $U set cycle 31 2>/dev/null; ok "cycle 31 refused" "$?" "1"
sh $U set cycle "1;reboot" 2>/dev/null; ok "a cycle that is not a number refused" "$?" "1"
sh $U set limit '$(reboot)' 2>/dev/null; ok "an allowance that is not a number refused" "$?" "1"
sh $U set limit none >/dev/null; ok "allowance taken away" "$(sh $U show | jsonfilter -e '@.limit_gb')" ""
ok "brief: no allowance is a dash" "$(sh $U brief)" "13000001010 13000006670 -"
sh $U set limit 100 >/dev/null; ok "brief: today, the plan month so far, the allowance" "$(sh $U brief)" "13000001010 13000006670 100"
sh $U set cycle 27 >/dev/null; ok "brief: a plan month that begins today holds today only" "$(sh $U brief)" "13000001010 13000001010 100"
sh $U set cycle 28 >/dev/null; ok "brief: a plan day still to come this month means the month began last month" "$(sh $U brief)" "13000001010 13000006670 100"
export FXUSAGE_NOW="2027-01-03 09:00:00"; ok "brief: the plan month began on the 28th, after the kept days" "$(sh $U brief)" "0 0 100"
sh $U set cycle 20 >/dev/null; ok "brief: over a year's end, nothing counted today yet" "$(sh $U brief)" "0 13000006670 100"
sh $U set cycle 1 >/dev/null; ok "brief: a new plan month, nothing in it" "$(sh $U brief)" "0 0 100"
export FXUSAGE_NOW="2026-12-27 00:40:00"; sh $U set cycle 17 >/dev/null; sh $U set limit none >/dev/null
printf 'CYCLE=5; touch /tmp/ut/pwned\nLIMIT=\n' > $T/usage.conf; sh $U show >/dev/null
ok "note: the settings file is read as shell (root-only file)" "$(ls $T/pwned 2>/dev/null | wc -l | tr -d ' ')" "1"
rm -rf $T/net/cell0; ok "device gone: says so, still valid" "$(sh $U show | jsonfilter -e '@.there')" "false"
sh $U tick; ok "device gone: count unchanged" "$(cat $T/run/day)" "2026-12-27 9000001000 4000000010"
# the keeper: stops cleanly and writes
mkdir -p $T/net/cell0/statistics; set_c 9000000500 4000000010; export FXUSAGE_EVERY=2
sh $U run & K=$!; sleep 3; kill $K; sleep 1
ok "the keeper counted and wrote at its stop" "$(tail -1 $T/usage)" "2026-12-27 9000001500 4000000020"
ok "the keeper is gone" "$(ps w | grep -c "[u]t-fx-usage run")" "0"
echo "$([ $bad = 0 ] && echo ALL PASS || echo FAILED)"; rm -rf $T $U
