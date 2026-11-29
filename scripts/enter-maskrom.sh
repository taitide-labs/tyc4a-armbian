#!/usr/bin/env bash
set -euo pipefail

# Trigger TYC4A Maskrom mode over SSH without opening the chassis by clearing
# the eMMC IDBlock header at LBA 64..127 (32 KiB) and rebooting into BootROM.
#
# WARNING: This operation prevents the existing OS from booting until a new
# image is flashed via rkdeveloptool.

HOST="tyc4a"
ASSUME_YES="no"
FORCE="no"
WAIT_SECONDS=30

usage() {
	cat <<'EOF'
Usage: scripts/enter-maskrom.sh [options] [ssh-host]

Options:
  -y, --yes           Skip interactive confirmation prompt
  -f, --force         Proceed even if Type-C data role is not [device]
  -w, --wait SEC      Seconds to wait for Maskrom USB enumeration (default: 30)
  -h, --help          Show this help message

Arguments:
  ssh-host            SSH target host (default: tyc4a)
EOF
}

while [ "$#" -gt 0 ]; do
	case "$1" in
		-y|--yes)
			ASSUME_YES="yes"
			shift
			;;
		-f|--force)
			FORCE="yes"
			shift
			;;
		-w|--wait)
			[ "$#" -ge 2 ] || { echo "ERROR: --wait requires a number of seconds" >&2; exit 2; }
			WAIT_SECONDS="$2"
			shift 2
			;;
		-h|--help)
			usage
			exit 0
			;;
		-*)
			echo "ERROR: unknown option: $1" >&2
			usage >&2
			exit 2
			;;
		*)
			HOST="$1"
			shift
			;;
	esac
done

if ! [[ "${WAIT_SECONDS}" =~ ^[0-9]+$ ]] || [ "${WAIT_SECONDS}" -le 0 ]; then
	echo "ERROR: --wait must be a positive integer (got: ${WAIT_SECONDS})" >&2
	exit 2
fi

if ! command -v rkdeveloptool >/dev/null 2>&1; then
	echo "ERROR: rkdeveloptool not found in PATH. Run ./scripts/install-rkdeveloptool.sh first." >&2
	exit 1
fi

echo "[enter-maskrom] Checking SSH connectivity and hardware state on '${HOST}'..."
PROBE_OUT="$(
	ssh -o ConnectTimeout=5 -tt "${HOST}" \
		'set -e; test -b /dev/mmcblk0; echo "MMC_OK"; if [ -r /sys/class/typec/port0/data_role ]; then echo "TYPEC_DATA=$(cat /sys/class/typec/port0/data_role)"; fi' \
		< /dev/null 2>/dev/null | tr -d '\r'
)" || {
	echo "ERROR: failed to connect to '${HOST}' or /dev/mmcblk0 is missing." >&2
	exit 1
}

if ! printf '%s\n' "${PROBE_OUT}" | grep -qx 'MMC_OK'; then
	echo "ERROR: /dev/mmcblk0 not verified on '${HOST}'." >&2
	exit 1
fi

TYPEC_LINE="$(printf '%s\n' "${PROBE_OUT}" | grep '^TYPEC_DATA=' | head -n 1 || true)"
if [ -n "${TYPEC_LINE}" ]; then
	echo "[enter-maskrom] Remote ${TYPEC_LINE}"
	if ! printf '%s\n' "${TYPEC_LINE}" | grep -q '\[device\]'; then
		if [ "${FORCE}" != "yes" ]; then
			echo "ERROR: Type-C data role is not [device]. Check that a data-capable USB-C cable is connected to this Mac (or pass --force)." >&2
			exit 1
		fi
		echo "[enter-maskrom] WARNING: continuing despite non-[device] Type-C role (--force)."
	fi
fi

if [ "${ASSUME_YES}" != "yes" ]; then
	cat <<EOF

WARNING: This will zero eMMC LBA 64..127 (IDBlock) on '${HOST}' and reboot.
The device will NOT boot its current OS again until you flash an image via rkdeveloptool.
EOF
	printf 'Continue? [y/N] '
	read -r answer
	case "${answer}" in
		y|Y|yes|YES) ;;
		*)
			echo "[enter-maskrom] Aborted."
			exit 0
			;;
	esac
fi

echo "[enter-maskrom] Clearing eMMC LBA 64..127 on '${HOST}' and rebooting into Maskrom..."
ssh -o ConnectTimeout=5 -tt "${HOST}" \
	'sudo dd if=/dev/zero of=/dev/mmcblk0 bs=512 seek=64 count=64 conv=fsync && sync && sudo reboot' \
	< /dev/null || true

echo "[enter-maskrom] Waiting up to ${WAIT_SECONDS}s for Maskrom device..."
for i in $(seq 1 "${WAIT_SECONDS}"); do
	out="$(rkdeveloptool ld 2>&1 || true)"
	if printf '%s\n' "${out}" | grep -qi 'Maskrom'; then
		echo "[enter-maskrom] Detected after ${i}s:"
		printf '%s\n' "${out}"
		exit 0
	fi
	sleep 1
done

echo "ERROR: Maskrom device did not appear within ${WAIT_SECONDS}s." >&2
echo "Check the USB-C data cable or press and hold Power for 10s then reconnect." >&2
exit 1
