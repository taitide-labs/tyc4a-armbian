#!/bin/sh
# Assemble a configfs USB Mass Storage gadget (U-disk with image backing)
# and bind it to the dwc3 UDC. Opt-in: exits cleanly if /root/usbdisk.img does
# not exist so it never interferes with normal Type-C OTG / USB Ethernet use.

set -eu

IMG=/root/usbdisk.img
G=/sys/kernel/config/usb_gadget/g1

[ -f "$IMG" ] || exit 0

UDC=""
for cand in fcc00000.dwc3 fcc00000.usb; do
	if [ -d "/sys/class/udc/$cand" ]; then
		UDC="$cand"
		break
	fi
done
if [ -z "$UDC" ]; then
	for d in /sys/class/udc/*; do
		[ -e "$d" ] || continue
		UDC="${d##*/}"
		break
	done
fi
[ -n "$UDC" ] || exit 0

mountpoint -q /sys/kernel/config || mount -t configfs configfs /sys/kernel/config

if [ ! -d "$G" ]; then
	mkdir -p "$G"
	echo 0x2207 > "$G/idVendor"     # Rockchip
	echo 0x0110 > "$G/idProduct"    # custom MSC
	echo 0x0100 > "$G/bcdDevice"
	echo 0x0200 > "$G/bcdUSB"

	mkdir -p "$G/strings/0x409"
	echo "tyc4a"          > "$G/strings/0x409/manufacturer"
	echo "tyc4a USB Disk" > "$G/strings/0x409/product"
	echo "000000000001"   > "$G/strings/0x409/serialnumber"

	mkdir -p "$G/functions/mass_storage.0"
	echo 1      > "$G/functions/mass_storage.0/stall"
	echo 0      > "$G/functions/mass_storage.0/lun.0/cdrom"
	echo 0      > "$G/functions/mass_storage.0/lun.0/ro"
	echo "$IMG" > "$G/functions/mass_storage.0/lun.0/file"

	mkdir -p "$G/configs/b.1"
	echo 500 > "$G/configs/b.1/MaxPower"
	mkdir -p "$G/configs/b.1/strings/0x409"
	echo "MSC" > "$G/configs/b.1/strings/0x409/configuration"
	[ -L "$G/configs/b.1/mass_storage.0" ] || ln -s "$G/functions/mass_storage.0" "$G/configs/b.1/mass_storage.0"
fi

# Bind only if UDC is not already bound
if [ ! -e "$G/UDC" ] || [ -z "$(cat "$G/UDC" 2>/dev/null || true)" ]; then
	echo "$UDC" > "$G/UDC" 2>/dev/null || true
fi
exit 0
