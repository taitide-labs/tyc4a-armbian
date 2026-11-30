#!/usr/bin/env bash
set -euo pipefail

# Reproducible Armbian build entrypoint for China Telecom TYC4A (RK3568B2).
# Syncs repository assets under armbian/ and firmware/ into armbian/build's
# userpatches/ and invokes upstream ./compile.sh, either natively on Linux
# (including GitHub Actions ubuntu-24.04-arm) or via an OrbStack VM on macOS.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

HOST_OS="$(uname -s)"
if [[ "${HOST_OS}" == "Linux" ]]; then
	NATIVE_BUILD="${NATIVE_BUILD:-yes}"
else
	NATIVE_BUILD="${NATIVE_BUILD:-no}"
fi

ORB_VM="${ORB_VM:-tyc4a-build}"
ARMBIAN_DIR="${ARMBIAN_DIR:-$HOME/armbian-build}"
BOARD="tyc4a"
BRANCH="vendor"
RELEASE="${RELEASE:-trixie}"
BUILD_MINIMAL="${BUILD_MINIMAL:-no}"
BUILD_DESKTOP="${BUILD_DESKTOP:-no}"
DESKTOP_ENVIRONMENT="${DESKTOP_ENVIRONMENT:-}"
DESKTOP_TIER="${DESKTOP_TIER:-}"
INCLUDE_LOCAL_SECRETS="${INCLUDE_LOCAL_SECRETS:-no}"
KERNEL_CONFIGURE="${KERNEL_CONFIGURE:-no}"
KERNEL_GIT="${KERNEL_GIT:-shallow}"
COMPRESS_OUTPUTIMAGE="${COMPRESS_OUTPUTIMAGE:-sha,img,zst}"
PREFER_DOCKER="${PREFER_DOCKER:-no}"

MODE="build"
DRY_RUN="no"
EXTRA_ARGS=()

usage() {
	cat <<EOF
Usage: $(basename "$0") [OPTIONS] [-- EXTRA_COMPILE_SH_ARGS...]

Options:
  --sync-only           Sync repo assets to userpatches/ and exit (no compile.sh)
  --dry-run             Sync repo assets and print the ./compile.sh command without running
  --kernel-only         Build only the kernel package (./compile.sh kernel)
  --uboot-only          Build only the U-Boot package (./compile.sh uboot)
  --desktop [ENV]       Enable desktop build (default ENV: gnome)
  --minimal             Build minimal CLI image (BUILD_MINIMAL=yes)
  --local-secrets       Opt in to bundling local/secrets/.local-{ssh.pub,wifi.env}
  --clean-release       Force-exclude local/secrets/ (default)
  --release REL         Debian/Ubuntu release (default: trixie)
  --native              Build directly on the local Linux host (default on Linux)
  --armbian-dir DIR     Path to upstream armbian/build checkout (default: ~/armbian-build)
  --vm NAME             OrbStack VM name on macOS (default: tyc4a-build)
  -h, --help            Show this help message

Environment overrides:
  NATIVE_BUILD, ORB_VM, ARMBIAN_DIR, RELEASE, BUILD_MINIMAL, BUILD_DESKTOP,
  DESKTOP_ENVIRONMENT, DESKTOP_TIER, INCLUDE_LOCAL_SECRETS,
  KERNEL_CONFIGURE, KERNEL_GIT, COMPRESS_OUTPUTIMAGE, PREFER_DOCKER
EOF
}

while [[ $# -gt 0 ]]; do
	case "$1" in
		--sync-only)
			MODE="sync-only"
			shift
			;;
		--dry-run)
			DRY_RUN="yes"
			shift
			;;
		--kernel-only)
			MODE="kernel"
			shift
			;;
		--uboot-only)
			MODE="uboot"
			shift
			;;
		--desktop)
			BUILD_DESKTOP="yes"
			BUILD_MINIMAL="no"
			if [[ $# -ge 2 && "$2" != -* ]]; then
				DESKTOP_ENVIRONMENT="$2"
				shift 2
			else
				DESKTOP_ENVIRONMENT="${DESKTOP_ENVIRONMENT:-gnome}"
				shift
			fi
			;;
		--minimal)
			BUILD_MINIMAL="yes"
			BUILD_DESKTOP="no"
			shift
			;;
		--local-secrets)
			INCLUDE_LOCAL_SECRETS="yes"
			shift
			;;
		--clean-release)
			INCLUDE_LOCAL_SECRETS="no"
			shift
			;;
		--release)
			if [[ $# -lt 2 || -z "${2:-}" ]]; then
				echo "ERROR: --release requires a release name." >&2
				exit 1
			fi
			RELEASE="$2"
			shift 2
			;;
		--native)
			NATIVE_BUILD="yes"
			shift
			;;
		--armbian-dir)
			if [[ $# -lt 2 || -z "${2:-}" ]]; then
				echo "ERROR: --armbian-dir requires a directory path." >&2
				exit 1
			fi
			ARMBIAN_DIR="$2"
			shift 2
			;;
		--vm)
			if [[ $# -lt 2 || -z "${2:-}" ]]; then
				echo "ERROR: --vm requires a VM name." >&2
				exit 1
			fi
			ORB_VM="$2"
			NATIVE_BUILD="no"
			shift 2
			;;
		-h|--help)
			usage
			exit 0
			;;
		--)
			shift
			EXTRA_ARGS+=("$@")
			break
			;;
		*)
			EXTRA_ARGS+=("$1")
			shift
			;;
	esac
done

emit_sync_script() {
	cat <<'SYNC_EOF'
set -euo pipefail

UP="${TARGET_ARMBIAN_DIR}/userpatches"

if [[ ! -d "${TARGET_ARMBIAN_DIR}" ]]; then
	echo "ERROR: ${TARGET_ARMBIAN_DIR} not found. Clone https://github.com/armbian/build first." >&2
	exit 1
fi

if [[ ! -d "${SRC_REPO_ROOT}" ]]; then
	echo "ERROR: Repo directory ${SRC_REPO_ROOT} not visible." >&2
	exit 1
fi

mkdir -p \
	"${UP}/config/boards" \
	"${UP}/config/kernel/fragments" \
	"${UP}/kernel/rk35xx-vendor-6.1/dt" \
	"${UP}/overlay/rootfs" \
	"${UP}/overlay/firmware"

# 1. Board config
if [[ -f "${SRC_REPO_ROOT}/armbian/board/tyc4a.conf" ]]; then
	install -m 644 "${SRC_REPO_ROOT}/armbian/board/tyc4a.conf" "${UP}/config/boards/tyc4a.conf"
else
	echo "ERROR: Missing armbian/board/tyc4a.conf" >&2
	exit 1
fi

# 2. Custom DTS + auto-patching config (auto-copies dt/ and patches arch/arm64/boot/dts/rockchip/Makefile)
cat > "${UP}/kernel/rk35xx-vendor-6.1/0000.patching_config.yaml" <<'YAML'
config:
  name: rk35xx-vendor-6.1-tyc4a
  kind: kernel
  type: vendor
  dts-directories:
    - { source: "dt", target: "arch/arm64/boot/dts/rockchip" }
  auto-patch-dt-makefile:
    - { directory: "arch/arm64/boot/dts/rockchip", config-var: "CONFIG_ARCH_ROCKCHIP" }
YAML

rsync -a --delete --include='*.dts' --include='*.dtsi' --exclude='*' \
	"${SRC_REPO_ROOT}/armbian/dts/" "${UP}/kernel/rk35xx-vendor-6.1/dt/"

# 3. Optional kernel patches
find "${UP}/kernel/rk35xx-vendor-6.1" -maxdepth 1 -name '*.patch' -delete
if compgen -G "${SRC_REPO_ROOT}/armbian/patches/*.patch" >/dev/null; then
	cp -a "${SRC_REPO_ROOT}/armbian/patches/"*.patch "${UP}/kernel/rk35xx-vendor-6.1/"
fi

# 4. Kernel config (full override if linux-rk35xx-vendor.config exists, otherwise fragments)
rm -f "${UP}/config/kernel/linux-rk35xx-vendor.config"
rm -f "${UP}/config/kernel/fragments/"*
if [[ -f "${SRC_REPO_ROOT}/armbian/kernel-config/linux-rk35xx-vendor.config" ]]; then
	install -m 644 "${SRC_REPO_ROOT}/armbian/kernel-config/linux-rk35xx-vendor.config" \
		"${UP}/config/kernel/linux-rk35xx-vendor.config"
fi
for f in "${SRC_REPO_ROOT}/armbian/kernel-config/"*.fragment \
         "${SRC_REPO_ROOT}/armbian/kernel-config/"*.cfg \
         "${SRC_REPO_ROOT}/armbian/kernel-config/"*.config; do
	[[ -f "${f}" ]] || continue
	[[ "$(basename "${f}")" == "linux-rk35xx-vendor.config" ]] && continue
	install -m 644 "${f}" "${UP}/config/kernel/fragments/$(basename "${f}")"
done

# 5. Image customization script and overlay payloads
if [[ -f "${SRC_REPO_ROOT}/armbian/overlay/customize-image.sh" ]]; then
	install -m 755 "${SRC_REPO_ROOT}/armbian/overlay/customize-image.sh" "${UP}/customize-image.sh"
fi

if [[ -d "${SRC_REPO_ROOT}/armbian/overlay/rootfs" ]]; then
	rsync -a --delete "${SRC_REPO_ROOT}/armbian/overlay/rootfs/" "${UP}/overlay/rootfs/"
fi

if [[ -d "${SRC_REPO_ROOT}/firmware" ]]; then
	rsync -a --delete "${SRC_REPO_ROOT}/firmware/" "${UP}/overlay/firmware/"
fi

# 6. Optional gitignored local secrets (opt-in only; clean release builds never bundle secrets)
rm -rf "${UP}/overlay/.local-wifi.env" "${UP}/overlay/.local-ssh.pub" "${UP}/overlay/ssh"
if [[ "${INCLUDE_LOCAL_SECRETS}" == "yes" ]]; then
	if [[ -f "${SRC_REPO_ROOT}/local/secrets/.local-wifi.env" ]]; then
		install -m 600 "${SRC_REPO_ROOT}/local/secrets/.local-wifi.env" "${UP}/overlay/.local-wifi.env"
	fi
	if [[ -f "${SRC_REPO_ROOT}/local/secrets/.local-ssh.pub" ]]; then
		install -m 600 "${SRC_REPO_ROOT}/local/secrets/.local-ssh.pub" "${UP}/overlay/.local-ssh.pub"
	fi
fi

echo "Synced userpatches summary:"
find "${UP}" -maxdepth 4 -not -path '*/.*' | sort
SYNC_EOF
}

if [[ "${NATIVE_BUILD}" == "yes" ]]; then
	if [[ "${HOST_OS}" != "Linux" ]]; then
		echo "ERROR: --native is only supported on Linux hosts." >&2
		exit 1
	fi
	# shellcheck disable=SC2088 # expand literal ~/ passed via CLI/env
	case "${ARMBIAN_DIR}" in
		'~/'*) ARMBIAN_DIR="${HOME}/${ARMBIAN_DIR#??}" ;;
	esac
	echo "==> Syncing TYC4A assets natively into '${ARMBIAN_DIR}/userpatches'..."
	TARGET_ARMBIAN_DIR="${ARMBIAN_DIR}" \
	SRC_REPO_ROOT="${REPO_ROOT}" \
	INCLUDE_LOCAL_SECRETS="${INCLUDE_LOCAL_SECRETS}" \
		bash -s < <(emit_sync_script)
else
	if ! command -v orb >/dev/null 2>&1; then
		echo "ERROR: OrbStack CLI 'orb' not found on PATH (pass --native on Linux)." >&2
		exit 1
	fi
	if ! orb list -q | tr -d '\r' | grep -qx "${ORB_VM}"; then
		echo "ERROR: OrbStack VM '${ORB_VM}' does not exist." >&2
		echo "Create it with: orb create ubuntu:noble ${ORB_VM} --arch arm64" >&2
		exit 1
	fi
	# Map host $HOME/... to VM $HOME/... (evaluated inside the VM shell)
	if [[ "${ARMBIAN_DIR}" == "${HOME}/"* ]]; then
		VM_ARMBIAN_DIR="\$HOME/${ARMBIAN_DIR#"${HOME}/"}"
	elif [[ "${ARMBIAN_DIR}" == "${HOME}" ]]; then
		VM_ARMBIAN_DIR="\$HOME"
	else
		VM_ARMBIAN_DIR="${ARMBIAN_DIR}"
	fi
	VM_REPO_ROOT="/mnt/mac${REPO_ROOT}"
	echo "==> Syncing TYC4A assets into OrbStack VM '${ORB_VM}' (${VM_ARMBIAN_DIR}/userpatches)..."
	emit_sync_script | orb -m "${ORB_VM}" bash -lc "
		TARGET_ARMBIAN_DIR=${VM_ARMBIAN_DIR}
		SRC_REPO_ROOT=$(printf '%q' "${VM_REPO_ROOT}")
		INCLUDE_LOCAL_SECRETS=$(printf '%q' "${INCLUDE_LOCAL_SECRETS}")
		export TARGET_ARMBIAN_DIR SRC_REPO_ROOT INCLUDE_LOCAL_SECRETS
		exec bash -s
	"
fi

if [[ "${MODE}" == "sync-only" ]]; then
	echo "==> Sync complete (--sync-only)."
	exit 0
fi

COMPILE_CMD=(
	./compile.sh
	"${MODE}"
	"BOARD=${BOARD}"
	"BRANCH=${BRANCH}"
	"RELEASE=${RELEASE}"
	"BUILD_MINIMAL=${BUILD_MINIMAL}"
	"BUILD_DESKTOP=${BUILD_DESKTOP}"
	"KERNEL_CONFIGURE=${KERNEL_CONFIGURE}"
	"KERNEL_GIT=${KERNEL_GIT}"
	"COMPRESS_OUTPUTIMAGE=${COMPRESS_OUTPUTIMAGE}"
)

if [[ "${NATIVE_BUILD}" == "yes" ]]; then
	COMPILE_CMD+=("PREFER_DOCKER=${PREFER_DOCKER}")
fi

if [[ "${BUILD_DESKTOP}" == "yes" && -n "${DESKTOP_ENVIRONMENT}" ]]; then
	COMPILE_CMD+=(
		"DESKTOP_ENVIRONMENT=${DESKTOP_ENVIRONMENT}"
		"DESKTOP_TIER=${DESKTOP_TIER:-minimal}"
		"DEST_LANG=zh_CN.UTF-8"
	)
fi

if [[ ${#EXTRA_ARGS[@]} -gt 0 ]]; then
	COMPILE_CMD+=("${EXTRA_ARGS[@]}")
fi

printf -v COMPILE_CMD_STR '%q ' "${COMPILE_CMD[@]}"

if [[ "${DRY_RUN}" == "yes" ]]; then
	if [[ "${NATIVE_BUILD}" == "yes" ]]; then
		echo "==> Dry run command (native in ${ARMBIAN_DIR}):"
	else
		echo "==> Dry run command (inside ${ORB_VM}:${VM_ARMBIAN_DIR}):"
	fi
	echo "    ${COMPILE_CMD_STR}"
	exit 0
fi

if [[ "${NATIVE_BUILD}" == "yes" ]]; then
	echo "==> Running native Armbian build in '${ARMBIAN_DIR}': ${COMPILE_CMD_STR}"
	(
		cd "${ARMBIAN_DIR}"
		"${COMPILE_CMD[@]}"
	) < /dev/null
	OUT_LOC="${ARMBIAN_DIR}/output/images/"
else
	echo "==> Running Armbian build in '${ORB_VM}': ${COMPILE_CMD_STR}"
	# Pipe through cat (and close stdin) so OrbStack does not allocate a PTY where `pv -c`
	# can block indefinitely waiting for terminal cursor-position (ESC[6n) replies.
	orb -m "${ORB_VM}" bash -lc "cd ${VM_ARMBIAN_DIR} && ${COMPILE_CMD_STR}" < /dev/null 2>&1 | cat
	OUT_LOC="${ORB_VM}:${VM_ARMBIAN_DIR}/output/images/"
fi

if [[ "${MODE}" == "build" ]]; then
	cat <<EOF

==> Build complete! Output images are in ${OUT_LOC}
==> Optional: If you want to preserve your device's factory Vendor Storage (LBA 7168), inject it before flashing:
    ./armbian/overlay/inject-vendor-storage.sh --vendor <your-vendor-storage.bin> <path/to/Armbian_*.img> /tmp/tyc4a-armbian-flash.img
EOF
fi
