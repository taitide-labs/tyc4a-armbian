#!/bin/bash
# Armbian userpatches/customize-image.sh for China Telecom TYC4A (RK3568B2)
# Executed inside the target rootfs chroot by armbian/build.
# Arguments passed by Armbian: $RELEASE $LINUXFAMILY $BOARD $BUILD_DESKTOP
# userpatches/overlay/ is bind-mounted at /tmp/overlay inside the chroot.

set -euo pipefail

RELEASE="${1:-trixie}"
LINUXFAMILY="${2:-rk35xx}"
BOARD="${3:-tyc4a}"
BUILD_DESKTOP="${4:-no}"

OVERLAY_DIR="/tmp/overlay"
ROOTFS_SRC="${OVERLAY_DIR}/rootfs"

log() {
	echo "[tyc4a-customize] $*"
}

set_kv() {
	local file="$1" key="$2" val="$3"
	if grep -qE "^#?[[:space:]]*${key}=" "${file}"; then
		sed -i -E "s|^#?[[:space:]]*${key}=.*|${key}=${val}|" "${file}"
	else
		printf '%s=%s\n' "${key}" "${val}" >> "${file}"
	fi
}

log "Starting customization: release=${RELEASE} family=${LINUXFAMILY} board=${BOARD} desktop=${BUILD_DESKTOP}"

# ------------------------------------------------------------------------------
# 1. Unified CLI hardware base: Mesa/Panfrost, audio (PipeWire/ALSA), brightness,
#    and board runtime utilities
# ------------------------------------------------------------------------------
log "Installing Mesa/Panfrost, audio, brightness, and board utility packages..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -q
apt-get install -y --no-install-recommends \
	i2c-tools \
	usbutils \
	rfkill \
	bluez \
	wpasupplicant \
	brightnessctl \
	pipewire \
	wireplumber \
	pipewire-pulse \
	pipewire-alsa \
	alsa-utils \
	libgl1-mesa-dri \
	libegl-mesa0 \
	libglx-mesa0 \
	libgbm1 \
	libgles2 \
	mesa-utils

if ls /usr/lib/aarch64-linux-gnu/dri/*panfrost* /usr/lib/aarch64-linux-gnu/dri/*rockchip* >/dev/null 2>&1; then
	log "Verified Mesa Panfrost/Rockchip DRI drivers present."
else
	log "WARNING: Panfrost/Rockchip DRI driver files not found in /usr/lib/aarch64-linux-gnu/dri/"
fi

# ------------------------------------------------------------------------------
# 2. Install RTL8822CS WiFi (rtw88) & Bluetooth (rtl_bt) firmware
# ------------------------------------------------------------------------------
FW_SRC=""
if [ -d "${OVERLAY_DIR}/firmware" ]; then
	FW_SRC="${OVERLAY_DIR}/firmware"
elif [ -d "${ROOTFS_SRC}/lib/firmware" ]; then
	FW_SRC="${ROOTFS_SRC}/lib/firmware"
fi

if [ -z "${FW_SRC}" ]; then
	echo "[tyc4a-customize] ERROR: firmware directory not found under ${OVERLAY_DIR}/firmware or ${ROOTFS_SRC}/lib/firmware" >&2
	exit 1
fi

log "Installing RTL8822CS WiFi & Bluetooth firmware from ${FW_SRC}..."
for fw in \
	rtw88/rtw8822c_fw.bin \
	rtw88/rtw8822c_wow_fw.bin \
	rtl_bt/rtl8822cs_fw.bin \
	rtl_bt/rtl8822cs_config.bin; do
	if [ ! -f "${FW_SRC}/${fw}" ]; then
		echo "[tyc4a-customize] ERROR: missing required firmware file: ${FW_SRC}/${fw}" >&2
		exit 1
	fi
	install -Dm644 -o root -g root "${FW_SRC}/${fw}" "/lib/firmware/${fw}"
done

# ------------------------------------------------------------------------------
# 3. Install board scripts, systemd units, modules, ZRAM sysctl & USB Ethernet
# ------------------------------------------------------------------------------
if [ ! -d "${ROOTFS_SRC}" ]; then
	echo "[tyc4a-customize] ERROR: rootfs overlay directory not found at ${ROOTFS_SRC}" >&2
	exit 1
fi

log "Installing board scripts into /usr/local/bin/..."
for script in \
	charge-led.sh \
	typec-sink-ensure.sh \
	usbdisk-gadget.sh \
	tyc4a-boot-diag.sh \
	tyc4a-audio-init.sh; do
	install -Dm755 -o root -g root "${ROOTFS_SRC}/usr/local/bin/${script}" "/usr/local/bin/${script}"
done

log "Installing systemd service units..."
for unit in \
	charge-led.service \
	typec-rebind.service \
	tyc4a-boot-diag.service \
	tyc4a-audio-init.service \
	usbdisk-gadget.service; do
	install -Dm644 -o root -g root "${ROOTFS_SRC}/etc/systemd/system/${unit}" "/etc/systemd/system/${unit}"
done

log "Installing kernel module autoload list (/etc/modules-load.d/tyc4a.conf)..."
install -Dm644 -o root -g root "${ROOTFS_SRC}/etc/modules-load.d/tyc4a.conf" "/etc/modules-load.d/tyc4a.conf"

log "Installing USB Ethernet (RTL8153) DHCP configs..."
install -Dm644 -o root -g root "${ROOTFS_SRC}/etc/systemd/network/10-tyc4a-usb-eth.network" "/etc/systemd/network/10-tyc4a-usb-eth.network"
if [ -d /etc/NetworkManager ] || command -v NetworkManager >/dev/null 2>&1; then
	install -Dm644 -o root -g root "${ROOTFS_SRC}/etc/NetworkManager/conf.d/99-tyc4a-usb-eth.conf" "/etc/NetworkManager/conf.d/99-tyc4a-usb-eth.conf"
fi

# ------------------------------------------------------------------------------
# 4. ZRAM 3.8G (lzo-rle) & VM tuning for 4GB RAM + hardware RTC clock setup
# ------------------------------------------------------------------------------
log "Configuring ZRAM (100% RAM ~3.8G, lzo-rle, swappiness=120, page-cluster=0)..."
install -Dm644 -o root -g root "${ROOTFS_SRC}/etc/sysctl.d/99-tyc4a-zram.conf" "/etc/sysctl.d/99-tyc4a-zram.conf"
ZRAM_CFG="/etc/default/armbian-zram-config"
if [ ! -f "${ZRAM_CFG}" ]; then
	install -d -m 755 -o root -g root /etc/default
	cat <<'EOF' > "${ZRAM_CFG}"
ENABLED=true
ZRAM_PERCENTAGE=100
SWAP_ALGORITHM=lzo-rle
EOF
else
	set_kv "${ZRAM_CFG}" "ENABLED" "true"
	set_kv "${ZRAM_CFG}" "ZRAM_PERCENTAGE" "100"
	set_kv "${ZRAM_CFG}" "SWAP_ALGORITHM" "lzo-rle"
fi

log "Masking fake-hwclock services (hardware rk808-rtc is present)..."
systemctl disable fake-hwclock.service 2>/dev/null || true
systemctl mask fake-hwclock-load.service fake-hwclock.service 2>/dev/null || true

# ------------------------------------------------------------------------------
# 5. Optional local-only provisioning hooks (when synced from local/secrets/)
#    Public builds without local/secrets/ use stock Armbian first-boot (root/1234).
# ------------------------------------------------------------------------------
if [ -f "${OVERLAY_DIR}/.local-ssh.pub" ] || [ -f "${OVERLAY_DIR}/ssh/authorized_keys" ]; then
	log "Found optional local SSH public key; provisioning /root/.ssh/authorized_keys..."
	install -d -m 700 -o root -g root /root/.ssh
	touch /root/.ssh/authorized_keys
	for keyfile in "${OVERLAY_DIR}/.local-ssh.pub" "${OVERLAY_DIR}/ssh/authorized_keys"; do
		[ -f "${keyfile}" ] || continue
		while IFS= read -r key; do
			[ -n "${key}" ] || continue
			grep -Fq "${key}" /root/.ssh/authorized_keys || echo "${key}" >> /root/.ssh/authorized_keys
		done < "${keyfile}"
	done
	chmod 600 /root/.ssh/authorized_keys
	chown root:root /root/.ssh/authorized_keys
	install -Dm644 -o root -g root \
		"${ROOTFS_SRC}/etc/ssh/sshd_config.d/99-tyc4a-root-key.conf" \
		"/etc/ssh/sshd_config.d/99-tyc4a-root-key.conf"
fi

WIFI_ENV="${OVERLAY_DIR}/.local-wifi.env"
if [ -f "${WIFI_ENV}" ]; then
	log "Found optional .local-wifi.env; provisioning WiFi auto-connect profile..."
	set +x
	WIFI_SSID=""
	WIFI_PSK=""
	WIFI_IPV4_METHOD="dhcp"
	WIFI_IPV4_ADDRESS=""
	WIFI_GATEWAY=""
	WIFI_DNS=""
	WIFI_IGNORE_AUTO_ROUTES="false"
	WIFI_IGNORE_AUTO_DNS="false"
	WIFI_IPV6="auto"
	# shellcheck disable=SC1090
	. "${WIFI_ENV}"

	if [ -n "${WIFI_SSID}" ] && [ -n "${WIFI_PSK}" ]; then
		NM_DIR="/etc/NetworkManager/system-connections"
		NM_FILE="${NM_DIR}/tyc4a-wifi.nmconnection"
		NM_UUID="6d4c7f20-8a5c-4e82-9d6a-747963346101"
		install -d -m 700 -o root -g root "${NM_DIR}"
		{
			cat <<EOF
[connection]
id=tyc4a-wifi
uuid=${NM_UUID}
type=wifi
autoconnect=true
autoconnect-priority=10

[wifi]
mode=infrastructure
ssid=${WIFI_SSID}

[wifi-security]
key-mgmt=wpa-psk
psk=${WIFI_PSK}

[ipv4]
EOF
			if [ "${WIFI_IPV4_METHOD}" = "static" ] && [ -n "${WIFI_IPV4_ADDRESS}" ]; then
				echo "method=manual"
				if [ -n "${WIFI_GATEWAY}" ]; then
					echo "address1=${WIFI_IPV4_ADDRESS},${WIFI_GATEWAY}"
				else
					echo "address1=${WIFI_IPV4_ADDRESS}"
				fi
			else
				echo "method=auto"
				[ "${WIFI_IGNORE_AUTO_ROUTES}" = "true" ] && echo "ignore-auto-routes=true"
				[ "${WIFI_IGNORE_AUTO_DNS}" = "true" ] && echo "ignore-auto-dns=true"
				if [ -n "${WIFI_GATEWAY}" ]; then
					echo "route1=0.0.0.0/0,${WIFI_GATEWAY},600"
				fi
			fi
			if [ -n "${WIFI_DNS}" ]; then
				echo "dns=${WIFI_DNS};"
			fi
			cat <<EOF

[ipv6]
method=${WIFI_IPV6}
EOF
		} > "${NM_FILE}"
		chmod 600 "${NM_FILE}"
		chown root:root "${NM_FILE}"
		log "Installed NetworkManager WiFi profile at ${NM_FILE} (mode 600)."

		if ! command -v NetworkManager >/dev/null 2>&1 && [ -d /etc/netplan ]; then
			NP_FILE="/etc/netplan/99-tyc4a-wifi.yaml"
			{
				cat <<EOF
network:
  version: 2
  renderer: networkd
  wifis:
    wlan0:
EOF
				if [ "${WIFI_IPV4_METHOD}" = "static" ] && [ -n "${WIFI_IPV4_ADDRESS}" ]; then
					echo "      dhcp4: false"
					echo "      addresses:"
					echo "        - ${WIFI_IPV4_ADDRESS}"
				else
					echo "      dhcp4: true"
					if [ "${WIFI_IGNORE_AUTO_ROUTES}" = "true" ] || [ "${WIFI_IGNORE_AUTO_DNS}" = "true" ]; then
						echo "      dhcp4-overrides:"
						[ "${WIFI_IGNORE_AUTO_ROUTES}" = "true" ] && echo "        use-routes: false"
						[ "${WIFI_IGNORE_AUTO_DNS}" = "true" ] && echo "        use-dns: false"
					fi
				fi
				if [ "${WIFI_IPV6}" = "disabled" ]; then
					echo "      dhcp6: false"
				fi
				if [ -n "${WIFI_GATEWAY}" ]; then
					echo "      routes:"
					echo "        - to: default"
					echo "          via: ${WIFI_GATEWAY}"
				fi
				if [ -n "${WIFI_DNS}" ]; then
					echo "      nameservers:"
					echo "        addresses:"
					echo "          - ${WIFI_DNS}"
				fi
				cat <<EOF
      access-points:
        "${WIFI_SSID}":
          auth:
            key-management: "psk"
            password: "${WIFI_PSK}"
EOF
			} > "${NP_FILE}"
			chmod 600 "${NP_FILE}"
			chown root:root "${NP_FILE}"
			log "Installed netplan WiFi profile at ${NP_FILE} (mode 600)."
		fi
	else
		log "WARNING: ${WIFI_ENV} missing WIFI_SSID or WIFI_PSK; skipping WiFi profile."
	fi
	unset WIFI_SSID WIFI_PSK WIFI_IPV4_METHOD WIFI_IPV4_ADDRESS WIFI_GATEWAY WIFI_DNS WIFI_IGNORE_AUTO_ROUTES WIFI_IGNORE_AUTO_DNS WIFI_IPV6
fi

# ------------------------------------------------------------------------------
# 6. Enable systemd services (keep usbdisk-gadget.service opt-in/disabled)
# ------------------------------------------------------------------------------
log "Enabling TYC4A systemd services..."
systemctl enable charge-led.service
systemctl enable typec-rebind.service
systemctl enable tyc4a-boot-diag.service
systemctl enable tyc4a-audio-init.service
systemctl enable ssh.service || systemctl enable sshd.service || true

if ! command -v NetworkManager >/dev/null 2>&1; then
	systemctl enable systemd-networkd.service || true
fi

systemctl disable usbdisk-gadget.service 2>/dev/null || true

# ------------------------------------------------------------------------------
# 7. Cleanup
# ------------------------------------------------------------------------------
apt-get clean
log "TYC4A image customization complete."
