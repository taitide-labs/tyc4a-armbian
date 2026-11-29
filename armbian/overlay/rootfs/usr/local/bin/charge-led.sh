#!/bin/sh
# charge-led (TYC4A, Linux 6.1)
# Drives the three charge status LEDs from kernel power_supply sysfs on uevents:
#   charge-led-l (red,   GPIO4_C3) : low battery (<15%) while discharging
#   charge-led-g (green, GPIO4_C4) : adapter present and charging
#   charge-led-w (white, GPIO4_C2) : adapter present and not charging (full)

set -eu

L="/sys/class/leds/charge-led-l/brightness"
G="/sys/class/leds/charge-led-g/brightness"
W="/sys/class/leds/charge-led-w/brightness"
AC_ONLINE="/sys/class/power_supply/bq25700-charger/online"
BAT_STATUS="/sys/class/power_supply/cw2015-battery/status"
BAT_CAP="/sys/class/power_supply/cw2015-battery/capacity"

prev=""

set3() {
	state="$1 $2 $3"
	[ "$state" = "$prev" ] && return 0
	[ -w "$L" ] && printf '%s\n' "$1" > "$L" 2>/dev/null || true
	[ -w "$G" ] && printf '%s\n' "$2" > "$G" 2>/dev/null || true
	[ -w "$W" ] && printf '%s\n' "$3" > "$W" 2>/dev/null || true
	prev="$state"
}

update_leds() {
	ac=0
	[ -r "$AC_ONLINE" ] && read -r ac < "$AC_ONLINE" 2>/dev/null || ac=0

	status=""
	[ -r "$BAT_STATUS" ] && read -r status < "$BAT_STATUS" 2>/dev/null || status=""

	if [ "$ac" = "1" ]; then
		if [ "$status" = "Charging" ]; then
			set3 0 255 0
		else
			set3 0 0 255
		fi
	else
		cap=""
		[ -r "$BAT_CAP" ] && read -r cap < "$BAT_CAP" 2>/dev/null || cap=""
		case "$cap" in
			''|*[!0-9]*)
				set3 0 0 0
				;;
			*)
				if [ "$cap" -lt 15 ]; then
					set3 255 0 0
				else
					set3 0 0 0
				fi
				;;
		esac
	fi
}

trap 'exit 0' INT TERM

update_leds

udevadm monitor --kernel --subsystem-match=power_supply | while IFS= read -r line; do
	case "$line" in
		KERNEL*)
			update_leds
			;;
	esac
done

exit 1
