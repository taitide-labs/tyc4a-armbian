#!/bin/sh
# Ensure Type-C lands in sink role at boot. The HUSB311 CC evaluation can
# mis-declare [source] on boot; a fresh i2c driver rebind re-rolls it.
# Stop conditions:
#   - 5-004e device not present
#   - role == [sink]*
#   - role == [source]* AND vbus5v0_typec1 regulator is enabled (real OTG host)

DEV="5-004e"
DEV_PATH="/sys/bus/i2c/devices/$DEV"
[ -d "$DEV_PATH" ] || exit 0

find_vreg() {
	for f in /sys/class/regulator/*/name; do
		[ -r "$f" ] || continue
		if [ "$(cat "$f" 2>/dev/null)" = "vbus5v0_typec1" ]; then
			dirname "$f"
			return
		fi
	done
}

find_port_role() {
	if [ -r /sys/class/typec/port0/power_role ]; then
		cat /sys/class/typec/port0/power_role 2>/dev/null
		return
	fi
	for f in /sys/class/typec/port*/power_role; do
		if [ -r "$f" ]; then
			cat "$f" 2>/dev/null
			return
		fi
	done
}

find_driver_dir() {
	if [ -L "$DEV_PATH/driver" ]; then
		readlink -f "$DEV_PATH/driver" 2>/dev/null
		return
	fi
	for d in /sys/bus/i2c/drivers/husb311 /sys/bus/i2c/drivers/et7303 /sys/bus/i2c/drivers/tcpci; do
		if [ -d "$d" ]; then
			echo "$d"
			return
		fi
	done
}

VREG=$(find_vreg)
DRV=$(find_driver_dir)
[ -n "$DRV" ] || exit 0

i=0
while [ $i -lt 8 ]; do
	role=$(find_port_role)
	case "$role" in
		*"[sink]"*)
			exit 0
			;;
		*"[source]"*)
			if [ -n "$VREG" ] && [ "$(cat "$VREG/state" 2>/dev/null)" = "enabled" ]; then
				exit 0   # real OTG source, leave it
			fi
			;;
	esac
	i=$((i + 1))
	echo "$DEV" > "$DRV/unbind" 2>/dev/null || true
	sleep 2
	echo "$DEV" > "$DRV/bind" 2>/dev/null || true
	sleep 4
done
exit 0
