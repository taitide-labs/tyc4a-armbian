#!/bin/sh
# charge-led (TYC4A, Linux 6.1)
# Drives the three charge status LEDs from kernel power_supply sysfs:
#   charge-led-l (red,   GPIO4_C3) : low battery (<15%) while discharging
#   charge-led-g (green, GPIO4_C4) : adapter present and charging
#   charge-led-w (white, GPIO4_C2) : adapter present and not charging (full)

L="/sys/class/leds/charge-led-l/brightness"
G="/sys/class/leds/charge-led-g/brightness"
W="/sys/class/leds/charge-led-w/brightness"
AC_ONLINE="/sys/class/power_supply/bq25700-charger/online"
BAT_STATUS="/sys/class/power_supply/cw2015-battery/status"
BAT_CAP="/sys/class/power_supply/cw2015-battery/capacity"

set3() {
	[ -w "$L" ] && echo "$1" > "$L" 2>/dev/null
	[ -w "$G" ] && echo "$2" > "$G" 2>/dev/null
	[ -w "$W" ] && echo "$3" > "$W" 2>/dev/null
}

while :; do
	ac=0
	[ -r "$AC_ONLINE" ] && read -r ac < "$AC_ONLINE" 2>/dev/null || ac=0

	status=""
	[ -r "$BAT_STATUS" ] && read -r status < "$BAT_STATUS" 2>/dev/null || status=""

	if [ "$ac" = 1 ]; then
		if [ "$status" = "Charging" ]; then
			set3 0 255 0
		else
			set3 0 0 255
		fi
	else
		cap=""
		[ -r "$BAT_CAP" ] && read -r cap < "$BAT_CAP" 2>/dev/null || cap=""
		if [ -n "$cap" ] && [ "$cap" -lt 15 ] 2>/dev/null; then
			set3 255 0 0
		else
			set3 0 0 0
		fi
	fi

	sleep 5
done
