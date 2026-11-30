# TYC4A 镜像定制与覆盖层说明

本目录包含面向中国电信天翼云笔电 TYC4A（RK3568B2 / 朝歌 Z97A / RH218 V01）的 Armbian `userpatches` 定制脚本、rootfs 覆盖层文件以及可选的 Vendor Storage 注入工具。

## 1. `userpatches` 同步结构

执行 [build-armbian.sh](../../scripts/build-armbian.sh) 时，仓库中的定制资产会同步至构建虚拟机的 `userpatches/` 目录：

```text
armbian/overlay/customize-image.sh       -->  userpatches/customize-image.sh
armbian/overlay/rootfs/                  -->  userpatches/overlay/rootfs/
firmware/                                -->  userpatches/overlay/firmware/
local/secrets/.local-wifi.env (仅 --local-secrets)  -->  userpatches/overlay/.local-wifi.env (mode 600)
local/secrets/.local-ssh.pub  (仅 --local-secrets)  -->  userpatches/overlay/.local-ssh.pub  (mode 600)
```

在 Armbian 构建 chroot 环境中，`userpatches/overlay/` 挂载于 `/tmp/overlay`，`customize-image.sh` 接收 `$RELEASE $LINUXFAMILY $BOARD $BUILD_DESKTOP` 参数执行根文件系统定制。

## 2. 镜像定制内容

[customize-image.sh](customize-image.sh) 为双版本构建提供以下适配：

### 基础版（`BUILD_DESKTOP=no`）

1. **图形、媒体权限与系统工具**：安装 Debian 13（`trixie`）Mesa Panfrost DRI 驱动（`libgl1-mesa-dri`、`libegl-mesa0`、`libglx-mesa0`、`libgbm1`、`libgles2`、`mesa-utils`），以及 `i2c-tools`、`usbutils`、`rfkill`、`bluez`、`wpasupplicant`、`brightnessctl`；安装 `/etc/udev/rules.d/60-media.rules` 为 `/dev/mpp_service`、`/dev/rga` 与 `dma_heap` 赋予 `video` 组 `0660` 权限与 `uaccess` 访问标签。
2. **无线固件**：将 `firmware/rtw88/` 与 `firmware/rtl_bt/` 安装至 `/lib/firmware/`（`0644`），蓝牙由 `serdev` 自动加载 `hci_uart`。
3. **音频栈与 RK809 初始化**：
   - 安装 `pipewire`、`wireplumber`、`pipewire-pulse`、`pipewire-alsa`、`alsa-utils`、`alsa-ucm-conf`、`rtkit`，并附带 `rockchip-hdmi0` UCM2 配置以关联 `rockchip-hdmi0 Jack` 热插拔状态（未接显示器时不暴露假 HDMI 输出）。
   - 部署 `tyc4a-audio-init.service`（`/usr/local/bin/tyc4a-audio-init.sh`），在首次启动时动态查找 RK809 声卡，将 `Playback Path` 设为 `SPK` 并将 `DAC` 音量设为安全范围 `242` 后通过 `alsactl store` 保存；完成后写入 `/var/lib/tyc4a/.audio-init-done`，后续启动不再覆盖用户设置。
4. **单 Type-C 与电源守护**：
   - `charge-led.service`：通过 `udevadm monitor` 监听内核 `power_supply` uevent，读取 `bq25700-charger` 与 `cw2015-battery` sysfs 状态驱动三色充电指示灯（零轮询）。
   - `usbdisk-gadget.service`：默认禁用，仅在存在 `/root/usbdisk.img` 且显式启用时挂载 U 盘 Gadget。
5. **4GB 内存 ZRAM 与硬件时钟**：
   - 将 `/etc/default/armbian-zram-config` 中的 `ZRAM_PERCENTAGE` 设为 `100`（约 3.8 GiB，其余沿用 Armbian 默认配置）。
   - 屏蔽 `fake-hwclock-load.service` 与 `fake-hwclock.service`，使用板载硬件时钟 `rk808-rtc`。
6. **首次引导与可选本地配置**：
   - 保留 Armbian 标准首次引导流程（`root` / `1234`）；公开发行构建默认不读取、不打包 `local/secrets/`。
   - 仅在传入 `--local-secrets`（或 `INCLUDE_LOCAL_SECRETS=yes`）时，将 `local/secrets/.local-ssh.pub` 与 `.local-wifi.env` 以 `0600` 权限同步注入开发测试镜像。

### GNOME 48 中文桌面版（`BUILD_DESKTOP=yes`）

在基础版之上执行以下桌面定制：

1. **软件源与中文环境**：将 `/etc/apt/sources.list.d/debian.sources` 与 `armbian.sources` 切换至清华 TUNA 镜像；生成 `zh_CN.UTF-8` 与 `en_US.UTF-8` locale，通过 `update-locale` 同步写入 `/etc/locale.conf`（`LANG=zh_CN.UTF-8`、`LANGUAGE=zh_CN:zh`、`LC_MESSAGES=zh_CN.UTF-8`），时区设为 `Asia/Shanghai`。
2. **GNOME 48、Dash-to-Dock 与硬件解码 Firefox ESR**：启用 `APT::Install-Recommends=true` 同批安装 `gnome-core`、`gnome-shell-extension-dashtodock`、`firefox-esr`、`firefox-esr-l10n-zh-cn`、`gnome-initial-setup`、`ibus-libpinyin`、`dconf-cli`、`fonts-noto-cjk`、`fonts-noto-color-emoji`，并从锁定版本源码构建安装 `rockchip-linux/mpp` + `woodyst/rockchip-vaapi`（`v1.0.12`），部署 `/etc/environment.d/60-tyc4a-vaapi.conf` 与 `/etc/firefox-esr/tyc4a-vaapi.js` 启用 Wayland VA-API 硬件视频解码；移除 Armbian 强制主页 `/etc/firefox-esr/policies/policies.json` 与 `/etc/firefox/policies/policies.json`，并在 `/etc/xdg/autostart/org.gnome.Software.desktop` 写入 `Hidden=true` 禁用后台常驻（仍可手动启动）。
3. **系统级 dconf 默认配置与 OOBE 输入源保护**：写入 `/etc/dconf/profile/user` 与 `/etc/dconf/db/local.d/01-tyc4a-desktop`，预设默认输入源（`ibus/libpinyin` 优先 + `xkb/us`）、窗口按钮（`minimize,maximize,close`）、顶部栏电量百分比、触控板轻点、底部常驻 `dash-to-dock`（`click-action='minimize'`）及关闭后台自动更新下载；同时通过 `/etc/dconf/profile/gnome-initial-setup` 与 `/etc/dconf/db/gis-tyc4a.d/` 仅在 OOBE 会话期间锁定输入源键，防止 `gis_keyboard_page_skip()` 覆写为英文优先，用户登录后 `/etc/dconf/profile/user` 仍保持完全可修改。
4. **原生首次引导**：部署 `/etc/gnome-initial-setup/vendor.conf`（`skip=language;keyboard;`），禁用 `armbian-firstrun-gui.service`、移除 `/root/.not_logged_in_yet`，启用 `gdm3.service` 与 `graphical.target`，首次开机直接进入原生中文 `gnome-initial-setup`。

## 3. 可选工具：注入 Vendor Storage

即使镜像中 `LBA 7168~7679` 留空，也不会影响系统启动、Wi-Fi、蓝牙或日常使用。仅当用户备份了自身设备的 256 KiB Vendor Storage（含出厂序列号与 MAC 地址）并希望写入新镜像时，可运行 [inject-vendor-storage.sh](inject-vendor-storage.sh)：

```bash
./armbian/overlay/inject-vendor-storage.sh \
  --vendor <your-vendor-storage.bin> \
  <path/to/Armbian_*.img> \
  /tmp/tyc4a-armbian-flash.img
```

脚本会拒绝操作块设备、拒绝覆写任何 `.bin` 或 `local/device-backup/`、`recovery/` 下的受保护文件，并在写入后校验目标切片的 SHA-256。
