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
	-o Dpkg::Options::="--force-confdef" \
	-o Dpkg::Options::="--force-confold" \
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
	alsa-ucm-conf \
	rtkit \
	libgl1-mesa-dri \
	libegl-mesa0 \
	libglx-mesa0 \
	libgbm1 \
	libgles2 \
	libva2 \
	libva-drm2 \
	libva-wayland2 \
	vainfo \
	mesa-utils

if compgen -G "/usr/lib/aarch64-linux-gnu/dri/*panfrost*" >/dev/null || \
   compgen -G "/usr/lib/aarch64-linux-gnu/dri/*rockchip*" >/dev/null; then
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
# 3. Install board scripts, systemd units, udev rules, ZRAM sizing & RTC mask
# ------------------------------------------------------------------------------
if [ ! -d "${ROOTFS_SRC}" ]; then
	echo "[tyc4a-customize] ERROR: rootfs overlay directory not found at ${ROOTFS_SRC}" >&2
	exit 1
fi

log "Installing board scripts into /usr/local/bin/..."
for script in \
	charge-led.sh \
	usbdisk-gadget.sh \
	tyc4a-audio-init.sh; do
	install -Dm755 -o root -g root "${ROOTFS_SRC}/usr/local/bin/${script}" "/usr/local/bin/${script}"
done

log "Installing systemd service units..."
for unit in \
	charge-led.service \
	tyc4a-audio-init.service \
	usbdisk-gadget.service; do
	install -Dm644 -o root -g root "${ROOTFS_SRC}/etc/systemd/system/${unit}" "/etc/systemd/system/${unit}"
done

log "Installing Rockchip VPU/RGA/DMA-BUF udev rules..."
install -Dm644 -o root -g root "${ROOTFS_SRC}/etc/udev/rules.d/60-media.rules" "/etc/udev/rules.d/60-media.rules"

log "Installing ALSA UCM2 profile for rockchip-hdmi0 jack detection..."
install -Dm644 -o root -g root \
	"${ROOTFS_SRC}/usr/share/alsa/ucm2/conf.d/rockchip-hdmi0/rockchip-hdmi0.conf" \
	"/usr/share/alsa/ucm2/conf.d/rockchip-hdmi0/rockchip-hdmi0.conf"
install -Dm644 -o root -g root \
	"${ROOTFS_SRC}/usr/share/alsa/ucm2/Rockchip/rockchip-hdmi0/HiFi.conf" \
	"/usr/share/alsa/ucm2/Rockchip/rockchip-hdmi0/HiFi.conf"

# ------------------------------------------------------------------------------
# 4. ZRAM 100% RAM (~3.8G on 4GB device) + hardware RTC clock setup
# ------------------------------------------------------------------------------
log "Configuring ZRAM size (ZRAM_PERCENTAGE=100 for 4GB RAM)..."
ZRAM_CFG="/etc/default/armbian-zram-config"
if [ -f "${ZRAM_CFG}" ]; then
	set_kv "${ZRAM_CFG}" "ZRAM_PERCENTAGE" "100"
else
	install -d -m 755 -o root -g root /etc/default
	printf 'ZRAM_PERCENTAGE=100\n' > "${ZRAM_CFG}"
fi

log "Masking fake-hwclock services (hardware rk808-rtc is present)..."
systemctl disable fake-hwclock.service 2>/dev/null || true
systemctl mask fake-hwclock-load.service fake-hwclock.service 2>/dev/null || true

# ------------------------------------------------------------------------------
# 5. GNOME 48 Chinese Desktop edition (only when BUILD_DESKTOP=yes)
#    Base edition (BUILD_DESKTOP=no) keeps stock Armbian first-boot (root/1234).
# ------------------------------------------------------------------------------
if [ "${BUILD_DESKTOP}" = "yes" ]; then
	log "Switching Debian and Armbian APT sources to Tsinghua TUNA mirror..."
	if [ -f /etc/apt/sources.list.d/debian.sources ]; then
		sed -i -E \
			-e 's#https?://deb\.debian\.org/debian/?#https://mirrors.tuna.tsinghua.edu.cn/debian#g' \
			-e 's#https?://security\.debian\.org(/debian-security)?/?#https://mirrors.tuna.tsinghua.edu.cn/debian-security#g' \
			/etc/apt/sources.list.d/debian.sources
	fi
	if [ -f /etc/apt/sources.list.d/armbian.sources ]; then
		sed -i -E \
			-e 's#https?://(apt|beta)\.armbian\.com/?#https://mirrors.tuna.tsinghua.edu.cn/armbian#g' \
			/etc/apt/sources.list.d/armbian.sources
	fi
	apt-get update

	log "Configuring zh_CN.UTF-8 / en_US.UTF-8 locales and Asia/Shanghai timezone..."
	command -v locale-gen >/dev/null 2>&1 || apt-get install -y --no-install-recommends locales
	sed -i -E 's/^#[[:space:]]*(zh_CN\.UTF-8[[:space:]]+UTF-8)/\1/; s/^#[[:space:]]*(en_US\.UTF-8[[:space:]]+UTF-8)/\1/' /etc/locale.gen
	grep -qxF 'zh_CN.UTF-8 UTF-8' /etc/locale.gen || printf 'zh_CN.UTF-8 UTF-8\n' >> /etc/locale.gen
	grep -qxF 'en_US.UTF-8 UTF-8' /etc/locale.gen || printf 'en_US.UTF-8 UTF-8\n' >> /etc/locale.gen
	locale-gen
	update-locale LANG=zh_CN.UTF-8 LANGUAGE=zh_CN:zh LC_MESSAGES=zh_CN.UTF-8

	ln -sf /usr/share/zoneinfo/Asia/Shanghai /etc/localtime
	printf 'Asia/Shanghai\n' > /etc/timezone
	dpkg-reconfigure -f noninteractive tzdata

	# Override Armbian's 71-armbian-no-recommends so gnome-core installs its
	# normal Debian Recommends. Use stock Debian firefox-esr (which supports
	# Wayland + VA-API RDD hardware decoding via rockchip-vaapi) instead of
	# Debian ARM64 chromium (which is built without libva).
	log "Installing GNOME 48 desktop, Firefox ESR, IBus Pinyin, and Noto CJK/Emoji fonts..."
	apt-get install -y \
		-o APT::Install-Recommends=true \
		-o Dpkg::Options::="--force-confdef" \
		-o Dpkg::Options::="--force-confold" \
		gnome-core \
		gnome-shell-extension-dashtodock \
		firefox-esr \
		firefox-esr-l10n-zh-cn \
		gnome-initial-setup \
		ibus-libpinyin \
		dconf-cli \
		fonts-noto-cjk \
		fonts-noto-color-emoji

	log "Building and installing Rockchip MPP + rockchip-vaapi (v1.0.12) for hardware video decode..."
	RK_MPP_REV="9b56348cc61393c84662e6d6dd78feae67773a36"
	RK_VAAPI_REV="08559e8a00e81b6bc8713943485310a88fd2b2b2"
	VAAPI_BUILD_DEPS=(git cmake ninja-build build-essential pkg-config libva-dev libdrm-dev)
	VAAPI_TEMP_DEPS=()
	for pkg in "${VAAPI_BUILD_DEPS[@]}"; do
		if ! dpkg-query -W -f='${Status}' "${pkg}" 2>/dev/null | grep -q "install ok installed"; then
			VAAPI_TEMP_DEPS+=("${pkg}")
		fi
	done
	if [ "${#VAAPI_TEMP_DEPS[@]}" -gt 0 ]; then
		apt-get install -y --no-install-recommends "${VAAPI_TEMP_DEPS[@]}"
	fi

	VAAPI_TMP="$(mktemp -d /tmp/tyc4a-vaapi.XXXXXX)"
	git clone --depth=1 https://github.com/rockchip-linux/mpp.git "${VAAPI_TMP}/mpp"
	if [ "$(git -C "${VAAPI_TMP}/mpp" rev-parse HEAD)" != "${RK_MPP_REV}" ]; then
		git -C "${VAAPI_TMP}/mpp" fetch --depth=1 origin "${RK_MPP_REV}"
		git -C "${VAAPI_TMP}/mpp" checkout --detach "${RK_MPP_REV}"
	fi
	cmake -S "${VAAPI_TMP}/mpp" -B "${VAAPI_TMP}/mpp/build" -G Ninja \
		-DCMAKE_BUILD_TYPE=Release \
		-DCMAKE_INSTALL_PREFIX=/usr \
		-DCMAKE_INSTALL_LIBDIR=lib/aarch64-linux-gnu \
		-DBUILD_TEST=OFF
	ninja -C "${VAAPI_TMP}/mpp/build"
	DESTDIR="${VAAPI_TMP}/stage" ninja -C "${VAAPI_TMP}/mpp/build" install

	git clone --depth=1 --branch v1.0.12 https://github.com/woodyst/rockchip-vaapi.git "${VAAPI_TMP}/rockchip-vaapi"
	if [ "$(git -C "${VAAPI_TMP}/rockchip-vaapi" rev-parse HEAD)" != "${RK_VAAPI_REV}" ]; then
		git -C "${VAAPI_TMP}/rockchip-vaapi" fetch --depth=1 origin "${RK_VAAPI_REV}"
		git -C "${VAAPI_TMP}/rockchip-vaapi" checkout --detach "${RK_VAAPI_REV}"
	fi
	make -C "${VAAPI_TMP}/rockchip-vaapi" -j"$(nproc)" \
		CFLAGS="-O2 -Wall -Wextra -fPIC -I${VAAPI_TMP}/stage/usr/include -I${VAAPI_TMP}/stage/usr/include/rockchip -Isrc $(pkg-config --cflags libva libdrm)" \
		LDFLAGS="-shared -L${VAAPI_TMP}/stage/usr/lib/aarch64-linux-gnu -lrockchip_mpp -ldrm -lpthread"

	cp -a "${VAAPI_TMP}/stage/usr/lib/aarch64-linux-gnu/librockchip_mpp.so"* /usr/lib/aarch64-linux-gnu/
	cp -a "${VAAPI_TMP}/stage/usr/lib/aarch64-linux-gnu/librockchip_vpu.so"* /usr/lib/aarch64-linux-gnu/ 2>/dev/null || true
	install -Dm755 -o root -g root \
		"${VAAPI_TMP}/rockchip-vaapi/rockchip_drv_video.so" \
		/usr/lib/aarch64-linux-gnu/dri/rockchip_drv_video.so
	ldconfig
	rm -rf "${VAAPI_TMP}"

	if [ "${#VAAPI_TEMP_DEPS[@]}" -gt 0 ]; then
		apt-get purge -y "${VAAPI_TEMP_DEPS[@]}"
		apt-get autoremove --purge -y
	fi

	log "Installing Rockchip VA-API session environment and Firefox ESR hardware decode prefs..."
	install -Dm644 -o root -g root \
		"${ROOTFS_SRC}/etc/environment.d/60-tyc4a-vaapi.conf" \
		/etc/environment.d/60-tyc4a-vaapi.conf
	install -Dm644 -o root -g root \
		"${ROOTFS_SRC}/etc/firefox-esr/tyc4a-vaapi.js" \
		/etc/firefox-esr/tyc4a-vaapi.js
	install -Dm644 -o root -g root \
		"${ROOTFS_SRC}/etc/gnome-initial-setup/vendor.conf" \
		/etc/gnome-initial-setup/vendor.conf

	# Remove Armbian's forced Firefox homepage/bookmarks policy so Firefox uses
	# its clean stock start page without the "managed by organization" banner.
	rm -f /etc/firefox-esr/policies/policies.json /etc/firefox/policies/policies.json

	# Disable gnome-software background autostart daemon (~200MB RAM + continuous
	# PackageKit resolve CPU on 4xA55); Software Center still works on demand.
	if [ -f /etc/xdg/autostart/org.gnome.Software.desktop ]; then
		if grep -q '^Hidden=' /etc/xdg/autostart/org.gnome.Software.desktop; then
			sed -i 's/^Hidden=.*/Hidden=true/' /etc/xdg/autostart/org.gnome.Software.desktop
		else
			printf 'Hidden=true\n' >> /etc/xdg/autostart/org.gnome.Software.desktop
		fi
	fi

	log "Configuring system-wide dconf desktop defaults..."
	install -d -m 755 -o root -g root \
		/etc/dconf/profile \
		/etc/dconf/db/local.d \
		/etc/dconf/db/gis-tyc4a.d/locks
	rm -f /etc/dconf/db/local.d/01-tyc4a-input
	cat > /etc/dconf/profile/user <<'EOF'
user-db:user
system-db:local
EOF
	# Even with skip=keyboard, gis_keyboard_page_skip() unconditionally writes
	# ('xkb', 'us') first into the OOBE user dconf DB, which copy-worker then
	# copies to the new user's ~/.config/dconf/user. Lock input-sources ONLY in
	# the gnome-initial-setup profile so real user sessions remain unlocked.
	cat > /etc/dconf/profile/gnome-initial-setup <<'EOF'
user-db:user
file-db:/usr/share/gnome-initial-setup/initial-setup-dconf-defaults
system-db:gis-tyc4a
EOF
	cat > /etc/dconf/db/gis-tyc4a.d/00-input-sources <<'EOF'
[org/gnome/desktop/input-sources]
sources=[('ibus', 'libpinyin'), ('xkb', 'us')]
current=uint32 0
EOF
	cat > /etc/dconf/db/gis-tyc4a.d/locks/input-sources <<'EOF'
/org/gnome/desktop/input-sources/sources
/org/gnome/desktop/input-sources/current
EOF
	cat > /etc/dconf/db/local.d/01-tyc4a-desktop <<'EOF'
[org/gnome/desktop/input-sources]
sources=[('ibus', 'libpinyin'), ('xkb', 'us')]

[org/gnome/desktop/wm/preferences]
button-layout='appmenu:minimize,maximize,close'

[org/gnome/desktop/interface]
show-battery-percentage=true

[org/gnome/desktop/peripherals/touchpad]
tap-to-click=true

[org/gnome/shell]
enabled-extensions=['dash-to-dock@micxgx.gmail.com', 'ubuntu-appindicators@ubuntu.com']

[org/gnome/shell/extensions/dash-to-dock]
dock-position='BOTTOM'
dock-fixed=true
click-action='minimize'

[org/gnome/software]
download-updates=false
download-updates-notify=false
EOF
	chmod 644 \
		/etc/dconf/profile/user \
		/etc/dconf/profile/gnome-initial-setup \
		/etc/dconf/db/gis-tyc4a.d/00-input-sources \
		/etc/dconf/db/gis-tyc4a.d/locks/input-sources \
		/etc/dconf/db/local.d/01-tyc4a-desktop
	dconf update

	# Use native GNOME Initial Setup (via GDM3) instead of Armbian's minimal
	# pre-GDM firstrun wizard so first boot has full GNOME cursor/Chinese UX.
	log "Switching desktop first-boot wizard to native GDM3 + gnome-initial-setup..."
	systemctl disable armbian-firstrun-gui.service 2>/dev/null || true
	rm -f /root/.not_logged_in_yet
	ln -sf /usr/lib/systemd/system/gdm3.service /etc/systemd/system/display-manager.service
	systemctl set-default graphical.target
fi

# ------------------------------------------------------------------------------
# 6. Optional local-only provisioning hooks (when synced from local/secrets/)
#    Public builds without local/secrets/ use stock Armbian first-boot (root/1234).
# ------------------------------------------------------------------------------
if [ -f "${OVERLAY_DIR}/.local-ssh.pub" ] || [ -f "${OVERLAY_DIR}/ssh/authorized_keys" ]; then
	log "Found optional local SSH public key; provisioning /root/.ssh/authorized_keys..."
	install -d -m 700 -o root -g root /root/.ssh
	touch /root/.ssh/authorized_keys
	for keyfile in "${OVERLAY_DIR}/.local-ssh.pub" "${OVERLAY_DIR}/ssh/authorized_keys"; do
		[ -f "${keyfile}" ] || continue
		while IFS= read -r key || [ -n "${key}" ]; do
			[ -n "${key}" ] || continue
			grep -Fqx "${key}" /root/.ssh/authorized_keys || printf '%s\n' "${key}" >> /root/.ssh/authorized_keys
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
				if [ "${WIFI_IGNORE_AUTO_ROUTES}" = "true" ]; then
					echo "ignore-auto-routes=true"
				fi
				if [ "${WIFI_IGNORE_AUTO_DNS}" = "true" ]; then
					echo "ignore-auto-dns=true"
				fi
				if [ -n "${WIFI_GATEWAY}" ]; then
					echo "route1=0.0.0.0/0,${WIFI_GATEWAY},600"
				fi
			fi
			if [ -n "${WIFI_DNS}" ]; then
				echo "dns=${WIFI_DNS%;};"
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
						if [ "${WIFI_IGNORE_AUTO_ROUTES}" = "true" ]; then
							echo "        use-routes: false"
						fi
						if [ "${WIFI_IGNORE_AUTO_DNS}" = "true" ]; then
							echo "        use-dns: false"
						fi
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
# 7. Enable systemd services (keep usbdisk-gadget.service opt-in/disabled)
# ------------------------------------------------------------------------------
log "Enabling TYC4A systemd services..."
systemctl enable charge-led.service
systemctl enable tyc4a-audio-init.service
systemctl enable ssh.service || systemctl enable sshd.service || true

systemctl disable usbdisk-gadget.service 2>/dev/null || true

# ------------------------------------------------------------------------------
# 8. Cleanup
# ------------------------------------------------------------------------------
apt-get clean
rm -rf /var/lib/apt/lists/*
log "TYC4A image customization complete."
