#!/bin/sh
# TYC4A early boot diagnostic dump -> /boot/tyc4a-boot-diag.log
# Critical when no UART serial adapter is attached: captures dmesg, DRM/eDP
# connectors, Panfrost/Mesa status, network/IP, and I2C power-chip registers
# onto /boot so they can be inspected over SSH or by mounting the eMMC.

LOG=/boot/tyc4a-boot-diag.log
PREV=/boot/tyc4a-boot-diag.prev.log

[ -d /boot ] || exit 0
[ -f "$LOG" ] && cp -f "$LOG" "$PREV" 2>/dev/null || true

section() {
	printf '\n==================== %s ====================\n' "$1"
}

write_report() {
	{
		echo "TYC4A Boot Diagnostic Report"
		echo "Timestamp: $(date -Is 2>/dev/null || date)"
		echo "Uptime:    $(cat /proc/uptime 2>/dev/null)"
		echo "Kernel:    $(uname -a)"
		echo "Cmdline:   $(cat /proc/cmdline 2>/dev/null)"
		if [ -r /etc/os-release ]; then
			grep -E '^(PRETTY_NAME|VERSION_ID|VERSION_CODENAME)=' /etc/os-release
		fi

		section "STORAGE & MOUNTS"
		lsblk -o NAME,SIZE,FSTYPE,MOUNTPOINT,UUID 2>&1 || true
		findmnt -o TARGET,SOURCE,FSTYPE,OPTIONS 2>&1 || true

		section "DRM / eDP / HDMI CONNECTORS"
		ls -la /dev/dri/ 2>&1 || true
		for c in /sys/class/drm/card*-*; do
			[ -d "$c" ] || continue
			name=$(basename "$c")
			status=$(cat "$c/status" 2>/dev/null)
			enabled=$(cat "$c/enabled" 2>/dev/null)
			modes=$(tr '\n' ' ' < "$c/modes" 2>/dev/null)
			echo "$name: status=${status:-?} enabled=${enabled:-?} modes=${modes:-none}"
		done
		for b in /sys/class/backlight/*; do
			[ -d "$b" ] || continue
			echo "backlight $(basename "$b"): brightness=$(cat "$b/brightness" 2>/dev/null)/$(cat "$b/max_brightness" 2>/dev/null) bl_power=$(cat "$b/bl_power" 2>/dev/null)"
		done

		section "GPU / PANFROST / MESA"
		lsmod 2>/dev/null | grep -iE 'panfrost|mali|drm|rockchip|rtw88|r8152|hci_uart|btrtl|cw2015|husb311|bq25700|sc8886' || true
		ls -la /usr/lib/aarch64-linux-gnu/dri/ 2>&1 || true
		if command -v eglinfo >/dev/null 2>&1; then
			timeout 5 eglinfo -B 2>&1 || true
		fi
		dmesg 2>/dev/null | grep -iE 'panfrost|mali|gpu|edp|vop|hdmi|drm|backlight' | tail -n 80 || true

		section "NETWORK & USB (RTL8153 / WiFi / BT)"
		ip -br a 2>&1 || ip a 2>&1 || true
		ip r 2>&1 || true
		lsusb 2>&1 || true
		rfkill list 2>&1 || true
		if command -v nmcli >/dev/null 2>&1; then
			nmcli -t dev status 2>&1 || true
		fi
		if command -v networkctl >/dev/null 2>&1; then
			networkctl list --no-pager 2>&1 || true
		fi

		section "I2C POWER CHIPS (RK809-5 / HUSB311 / CW2015 / SC8886S)"
		if command -v i2cdetect >/dev/null 2>&1; then
			for bus in 0 5; do
				if [ -e "/dev/i2c-$bus" ]; then
					echo "--- i2cdetect -y $bus ---"
					i2cdetect -y "$bus" 2>&1 || true
				else
					echo "/dev/i2c-$bus not present"
				fi
			done
		else
			echo "i2cdetect not installed"
		fi
		if command -v i2cget >/dev/null 2>&1 && [ -e /dev/i2c-5 ]; then
			echo "--- SC8886S (5-006b) registers ---"
			for reg in 0x00 0x02 0x04 0x20 0x22 0x3f; do
				val=$(i2cget -y -f 5 0x6b "$reg" w 2>&1 || true)
				echo "  reg $reg = $val"
			done
		fi
		echo "--- power_supply ---"
		for ps in /sys/class/power_supply/*; do
			[ -d "$ps" ] || continue
			echo "$(basename "$ps"): type=$(cat "$ps/type" 2>/dev/null) status=$(cat "$ps/status" 2>/dev/null) cap=$(cat "$ps/capacity" 2>/dev/null) uV=$(cat "$ps/voltage_now" 2>/dev/null) uA=$(cat "$ps/current_now" 2>/dev/null) online=$(cat "$ps/online" 2>/dev/null)"
		done
		echo "--- typec ---"
		for p in /sys/class/typec/port*; do
			[ -d "$p" ] || continue
			echo "$(basename "$p"): power_role=$(cat "$p/power_role" 2>/dev/null) data_role=$(cat "$p/data_role" 2>/dev/null) port_type=$(cat "$p/port_type" 2>/dev/null)"
		done
		echo "--- extcon ---"
		for e in /sys/class/extcon/*; do
			[ -d "$e" ] || continue
			echo "$(basename "$e"): $(tr '\n' ' ' < "$e/state" 2>/dev/null)"
		done

		section "SYSTEMD FAILED UNITS"
		systemctl --failed --no-pager 2>&1 || true

		section "DMESG (FULL)"
		dmesg -T 2>&1 || dmesg 2>&1 || true
	} > "$LOG"
	sync
}

# Write initial diagnostic dump immediately so early crashes/freezes are captured
write_report

# If no non-loopback IPv4 address is assigned yet, wait briefly for RTL8153 DHCP
# and append an updated network snapshot
if ! ip -4 -o addr show scope global 2>/dev/null | grep -q 'inet '; then
	sleep 8
	{
		section "DELAYED NETWORK SNAPSHOT (+8s)"
		date -Is 2>/dev/null || date
		ip -br a 2>&1 || ip a 2>&1 || true
		ip r 2>&1 || true
	} >> "$LOG"
	sync
fi

exit 0
