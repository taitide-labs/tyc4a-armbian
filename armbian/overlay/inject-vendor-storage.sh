#!/usr/bin/env bash
# Non-destructive post-build helper: inject TYC4A factory vendor storage
# (SN + MAC, 256 KiB at LBA 7168..7679) into a built Armbian disk image file.
#
# Safety guarantees:
#   - Operates ONLY on regular image files (refuses block devices /dev/*).
#   - Does NOT invoke rkdeveloptool or perform any flashing.
#   - Writes to a separate output image by default unless --in-place is passed.
#   - Refuses to overwrite any .bin file, VENDOR_BIN, or files under local/device-backup/.
#   - Verifies SHA-256 of the injected 256 KiB slice after writing.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
DEFAULT_VENDOR_BIN="${REPO_ROOT}/local/device-backup/tyc4a_stock_vendor_storage.bin"
VENDOR_BIN="${VENDOR_BIN:-}"
LBA_SEEK=7168
EXPECTED_BYTES=262144  # 512 sectors * 512 bytes

usage() {
	cat <<EOF
Usage:
  $(basename "$0") [--vendor <path>] <input.img> [output.img]
  $(basename "$0") [--vendor <path>] --in-place <target.img>

Options:
  --vendor, -v <path>   Path to your 256 KiB Vendor Storage backup (LBA 7168..7679).
                        Defaults to VENDOR_BIN env var or
                        local/device-backup/tyc4a_stock_vendor_storage.bin if present.
  --in-place            Modify <target.img> directly instead of writing a new file.
  -h, --help            Show this help message.

Injects the 256 KiB Vendor Storage blob at LBA ${LBA_SEEK} (byte offset $((LBA_SEEK * 512)))
before Maskrom flashing. Never touches block devices or calls rkdeveloptool.
EOF
}

IN_PLACE=0
POSITIONAL=()

while [ $# -gt 0 ]; do
	case "$1" in
		-h|--help)
			usage
			exit 0
			;;
		--vendor|-v)
			if [ $# -lt 2 ] || [ -z "${2:-}" ]; then
				echo "ERROR: --vendor requires a file path." >&2
				exit 1
			fi
			VENDOR_BIN="$2"
			shift 2
			;;
		--vendor=*)
			VENDOR_BIN="${1#*=}"
			shift
			;;
		--in-place)
			IN_PLACE=1
			shift
			;;
		--)
			shift
			while [ $# -gt 0 ]; do
				POSITIONAL+=("$1")
				shift
			done
			;;
		-*)
			echo "ERROR: unknown option: $1" >&2
			usage >&2
			exit 1
			;;
		*)
			POSITIONAL+=("$1")
			shift
			;;
	esac
done

if [ ${#POSITIONAL[@]} -lt 1 ] || [ ${#POSITIONAL[@]} -gt 2 ]; then
	usage >&2
	exit 1
fi

if [ -z "${VENDOR_BIN}" ]; then
	if [ -f "${DEFAULT_VENDOR_BIN}" ]; then
		VENDOR_BIN="${DEFAULT_VENDOR_BIN}"
	else
		echo "ERROR: no vendor storage binary specified and default backup not found at:" >&2
		echo "       ${DEFAULT_VENDOR_BIN}" >&2
		echo "       Pass --vendor <your-vendor-storage.bin> (256 KiB dump of eMMC LBA 7168..7679)." >&2
		exit 1
	fi
fi

INPUT_IMG="${POSITIONAL[0]}"
OUTPUT_IMG="${POSITIONAL[1]:-}"

if [ "${IN_PLACE}" -eq 1 ] && [ -n "${OUTPUT_IMG}" ]; then
	echo "ERROR: --in-place cannot be combined with [output.img]." >&2
	exit 1
fi

if [ ! -f "${INPUT_IMG}" ] || [ -b "${INPUT_IMG}" ] || [ -c "${INPUT_IMG}" ]; then
	echo "ERROR: input must be an existing regular image file (not a block device): ${INPUT_IMG}" >&2
	exit 1
fi

if [ ! -f "${VENDOR_BIN}" ]; then
	echo "ERROR: vendor storage binary not found: ${VENDOR_BIN}" >&2
	exit 1
fi

get_size() {
	if stat -f%z "$1" >/dev/null 2>&1; then
		stat -f%z "$1"
	else
		stat -c%s "$1"
	fi
}

sha256_file() {
	if command -v shasum >/dev/null 2>&1; then
		shasum -a 256 "$1" | awk '{print $1}'
	else
		sha256sum "$1" | awk '{print $1}'
	fi
}

VENDOR_SIZE="$(get_size "${VENDOR_BIN}")"
if [ "${VENDOR_SIZE}" -ne "${EXPECTED_BYTES}" ]; then
	echo "ERROR: vendor storage size is ${VENDOR_SIZE} bytes, expected ${EXPECTED_BYTES} bytes." >&2
	exit 1
fi

MIN_IMG_SIZE=$(( (LBA_SEEK + 512) * 512 ))
IMG_SIZE="$(get_size "${INPUT_IMG}")"
if [ "${IMG_SIZE}" -lt "${MIN_IMG_SIZE}" ]; then
	echo "ERROR: image ${INPUT_IMG} is too small (${IMG_SIZE} bytes < ${MIN_IMG_SIZE} bytes)." >&2
	exit 1
fi

canonical_path() {
	local p="$1"
	local dir base
	dir="$(dirname "$p")"
	base="$(basename "$p")"
	if [ -d "$dir" ]; then
		echo "$(cd "$dir" && pwd -P)/${base}"
	else
		echo "$p"
	fi
}

VENDOR_CANON="$(canonical_path "${VENDOR_BIN}")"
BACKUP_CANON="$(cd "${REPO_ROOT}/local/device-backup" 2>/dev/null && pwd -P || true)"
RECOVERY_CANON="$(cd "${REPO_ROOT}/recovery" 2>/dev/null && pwd -P || true)"

if [ "${INPUT_IMG}" -ef "${VENDOR_BIN}" ]; then
	echo "ERROR: input image resolves to VENDOR_BIN (${VENDOR_BIN}); refusing." >&2
	exit 1
fi

if [ "${IN_PLACE}" -eq 1 ]; then
	INPUT_CANON="$(canonical_path "${INPUT_IMG}")"
	if [ -n "${BACKUP_CANON}" ] && [[ "${INPUT_CANON}" == "${BACKUP_CANON}"/* ]]; then
		echo "ERROR: refusing to modify file inside local/device-backup/: ${INPUT_IMG}" >&2
		exit 1
	fi
	if [ -n "${RECOVERY_CANON}" ] && [[ "${INPUT_CANON}" == "${RECOVERY_CANON}"/* ]]; then
		echo "ERROR: refusing to modify file inside recovery/ directory: ${INPUT_IMG}" >&2
		exit 1
	fi
	if [[ "${INPUT_IMG}" == *.bin ]]; then
		echo "ERROR: refusing to modify .bin file in place: ${INPUT_IMG}" >&2
		exit 1
	fi
	TARGET_IMG="${INPUT_IMG}"
else
	if [ -z "${OUTPUT_IMG}" ]; then
		OUTPUT_IMG="${INPUT_IMG%.img}.vendor.img"
		if [ "${OUTPUT_IMG}" = "${INPUT_IMG}" ]; then
			OUTPUT_IMG="${INPUT_IMG}.vendor.img"
		fi
	fi
	if [ -b "${OUTPUT_IMG}" ] || [ -c "${OUTPUT_IMG}" ]; then
		echo "ERROR: output must not be a block/char device: ${OUTPUT_IMG}" >&2
		exit 1
	fi
	OUTPUT_CANON="$(canonical_path "${OUTPUT_IMG}")"
	if [ "${OUTPUT_IMG}" -ef "${VENDOR_BIN}" ] || [ "${OUTPUT_CANON}" = "${VENDOR_CANON}" ]; then
		echo "ERROR: output path resolves to VENDOR_BIN (${VENDOR_BIN}); refusing to overwrite factory backup!" >&2
		exit 1
	fi
	if [ -n "${BACKUP_CANON}" ] && [[ "${OUTPUT_CANON}" == "${BACKUP_CANON}"/* ]]; then
		echo "ERROR: refusing to write output image inside local/device-backup/: ${OUTPUT_IMG}" >&2
		exit 1
	fi
	if [ -n "${RECOVERY_CANON}" ] && [[ "${OUTPUT_CANON}" == "${RECOVERY_CANON}"/* ]]; then
		echo "ERROR: refusing to write output image inside recovery/ directory: ${OUTPUT_IMG}" >&2
		exit 1
	fi
	if [[ "${OUTPUT_IMG}" == *.bin ]]; then
		echo "ERROR: refusing to write or overwrite .bin file: ${OUTPUT_IMG}" >&2
		exit 1
	fi
	echo "Copying ${INPUT_IMG} -> ${OUTPUT_IMG}..."
	cp -f "${INPUT_IMG}" "${OUTPUT_IMG}"
	TARGET_IMG="${OUTPUT_IMG}"
fi

echo "Injecting ${VENDOR_BIN} into ${TARGET_IMG} at LBA ${LBA_SEEK}..."
dd if="${VENDOR_BIN}" of="${TARGET_IMG}" bs=512 seek="${LBA_SEEK}" conv=notrunc status=none

TMP_VERIFY="$(mktemp)"
trap 'rm -f "${TMP_VERIFY}"' EXIT
dd if="${TARGET_IMG}" of="${TMP_VERIFY}" bs=512 skip="${LBA_SEEK}" count=512 status=none

SRC_SHA="$(sha256_file "${VENDOR_BIN}")"
DST_SHA="$(sha256_file "${TMP_VERIFY}")"
if [ "${SRC_SHA}" != "${DST_SHA}" ]; then
	echo "ERROR: SHA-256 verification failed! src=${SRC_SHA} dst=${DST_SHA}" >&2
	exit 1
fi

echo "Verified LBA ${LBA_SEEK}..$((LBA_SEEK + 511)) SHA-256: ${DST_SHA}"
echo "Ready image: ${TARGET_IMG}"
echo ""
echo "Manual Maskrom flash steps (run only when device is in Maskrom mode):"
echo "  rkdeveloptool ld"
echo "  rkdeveloptool db recovery/tyc4a-rk3568-maskrom-loader.bin"
echo "  sleep 6"
echo "  rkdeveloptool ld"
echo "  rkdeveloptool wl 0 \"${TARGET_IMG}\""
echo "  rkdeveloptool rd"
