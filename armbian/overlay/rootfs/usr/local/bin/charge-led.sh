#!/bin/sh
# charge-led (TYC4A, Linux 6.1 / Debian 13)
# Drives the three charge LEDs from the SC8886S / BQ25703A charger chip's live
# register state (i2cget on bus 5, addr 0x6b, reg 0x20), bypassing any stale
# regmap cache.
#   bit15 AC_STAT  (adapter present)
#   bit10 IN_FCHRG (fast charging active)
# Self-heal: on replug the charge-enable path can zero ICHG (reg 0x02) — rewrite
# 2.5A (0x09c0) whenever adapter is present but ICHG == 0.
#   charge-led-l (red,   GPIO4_C3) : low battery (<15%) while discharging
#   charge-led-g (green, GPIO4_C4) : fast charging
#   charge-led-w (white, GPIO4_C2) : adapter present, not charging (full)

L=/sys/class/leds/charge-led-l/brightness
G=/sys/class/leds/charge-led-g/brightness
W=/sys/class/leds/charge-led-w/brightness

set3() {
	[ -w "$L" ] && echo "$1" > "$L" 2>/dev/null
	[ -w "$G" ] && echo "$2" > "$G" 2>/dev/null
	[ -w "$W" ] && echo "$3" > "$W" 2>/dev/null
}

hex() {
	printf '%d' "0x$1" 2>/dev/null || echo 0
}

find_bat_capacity() {
	if [ -r /sys/class/power_supply/cw2015-battery/capacity ]; then
		cat /sys/class/power_supply/cw2015-battery/capacity 2>/dev/null
		return
	fi
	for p in /sys/class/power_supply/*cw2015*/capacity /sys/class/power_supply/BAT*/capacity; do
		if [ -r "$p" ]; then
			cat "$p" 2>/dev/null
			return
		fi
	done
}

# Returns 0 if any extcon device reports a dedicated/fast/PD charger
is_high_power_extcon() {
	found_extcon=0
	for st in /sys/class/extcon/*/state; do
		[ -r "$st" ] || continue
		found_extcon=1
		if grep -qE '^(DCP|FAST-CHARGER|TA|USB-PD)=1$' "$st" 2>/dev/null; then
			return 0
		fi
	done
	# If no extcon sysfs exists at all on 6.1, do not artificially cap to 500mA
	[ "$found_extcon" = 0 ] && return 0
	return 1
}

while :; do
	if [ ! -e /dev/i2c-5 ]; then
		sleep 3
		continue
	fi

	s=$(i2cget -y -f 5 0x6b 0x20 w 2>/dev/null)
	if [ -z "$s" ]; then
		sleep 3
		continue
	fi
	s=${s#0x}
	st=$(hex "$s")
	ac=$(( (st >> 15) & 1 ))
	fchrg=$(( (st >> 10) & 1 ))

	if [ "$ac" = 1 ] && [ "$fchrg" = 0 ]; then
		# Adapter present but not charging: repair a zeroed ICHG setpoint
		ichg=$(i2cget -y -f 5 0x6b 0x02 w 2>/dev/null)
		if [ "$ichg" = "0x0000" ]; then
			i2cset -y -f 5 0x6b 0x02 0x09c0 w 2>/dev/null
		fi
	fi

	# Input current guard: the charger driver re-writes 3.2A on attach events.
	# On a plain USB host port (SDP: no DCP/FAST-CHARGER/PD) that browns the bus
	# out and cycles the link; re-assert a safe 500mA input limit each poll.
	if [ "$ac" = 1 ]; then
		if ! is_high_power_extcon; then
			i2cset -y -f 5 0x6b 0x3f 0x0a00 w 2>/dev/null
		fi
	fi

	if [ "$ac" = 1 ] && [ "$fchrg" = 1 ]; then
		set3 0 255 0
	elif [ "$ac" = 1 ]; then
		set3 0 0 255
	else
		cap=$(find_bat_capacity)
		if [ -n "$cap" ] && [ "$cap" -lt 15 ] 2>/dev/null; then
			set3 255 0 0
		else
			set3 0 0 0
		fi
	fi
	sleep 3
done
