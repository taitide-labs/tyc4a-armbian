# TYC4A 镜像定制与覆盖层说明

本目录包含面向中国电信天翼云笔电 TYC4A（RK3568B2 / 朝歌 Z97A / RH218 V01）的 Armbian `userpatches` 定制脚本、rootfs 覆盖层文件以及可选的 Vendor Storage 注入工具。

## 1. `userpatches` 同步结构

执行 [build-armbian.sh](../../scripts/build-armbian.sh) 时，仓库中的定制资产会同步至构建虚拟机的 `userpatches/` 目录：

```text
armbian/overlay/customize-image.sh       -->  userpatches/customize-image.sh
armbian/overlay/rootfs/                  -->  userpatches/overlay/rootfs/
firmware/                                -->  userpatches/overlay/firmware/
local/secrets/.local-wifi.env (可选)     -->  userpatches/overlay/.local-wifi.env (mode 600)
local/secrets/.local-ssh.pub  (可选)     -->  userpatches/overlay/.local-ssh.pub  (mode 600)
```

在 Armbian 构建 chroot 环境中，`userpatches/overlay/` 挂载于 `/tmp/overlay`，`customize-image.sh` 接收 `$RELEASE $LINUXFAMILY $BOARD $BUILD_DESKTOP` 参数执行根文件系统定制。

## 2. 镜像定制内容

[customize-image.sh](customize-image.sh) 为基础镜像及所有桌面版（如 GNOME 桌面版）统一提供以下底层硬件适配与调优：

1. **图形与系统工具**：安装 Debian 13（`trixie`）Mesa Panfrost DRI 驱动（`libgl1-mesa-dri`、`libegl-mesa0`、`libglx-mesa0`、`libgbm1`、`libgles2`、`mesa-utils`），以及 `i2c-tools`、`usbutils`、`rfkill`、`bluez`、`wpasupplicant`、`brightnessctl`。
2. **无线固件与内核模块**：将 `firmware/rtw88/` 与 `firmware/rtl_bt/` 安装至 `/lib/firmware/`（`0644`），并通过 `/etc/modules-load.d/tyc4a.conf` 预加载 `i2c-dev` 与 `hci_uart`。
3. **音频栈与 RK809 初始化**：
   - 安装 `pipewire`、`wireplumber`、`pipewire-pulse`、`pipewire-alsa`、`alsa-utils`。
   - 部署 `tyc4a-audio-init.service`（`/usr/local/bin/tyc4a-audio-init.sh`），在首次启动时动态查找 RK809 声卡，将 `Playback Path` 设为 `SPK` 并将 `DAC` 音量设为安全范围 `242` 后通过 `alsactl store` 保存；完成后写入 `/var/lib/tyc4a/.audio-init-done`，后续启动不再覆盖用户设置。
4. **单 Type-C 与电源守护**：
   - `charge-led.service`：轮询 `SC8886S`（`5-006b`）寄存器维护三色充电指示灯，并在插拔或普通 USB 主机口供电时保护输入/充电电流。
   - `typec-rebind.service`：通过 `typec-sink-ensure.sh` 匹配 `*[sink]*` / `*[source]*` 角色状态，仅在 `5-004e` 异常卡住时执行重绑定，避免无谓触发驱动卸载。
   - `usbdisk-gadget.service`：默认禁用，仅在存在 `/root/usbdisk.img` 且显式启用时挂载 U 盘 Gadget。
5. **4GB 内存 ZRAM 与硬件时钟**：
   - 将 `/etc/default/armbian-zram-config` 配置为 `ZRAM_PERCENTAGE=100`、`SWAP_ALGORITHM=lzo-rle`（约 3.8 GiB），并通过 `/etc/sysctl.d/99-tyc4a-zram.conf` 设置 `vm.swappiness = 120` 与 `vm.page-cluster = 0`。
   - 屏蔽 `fake-hwclock-load.service` 与 `fake-hwclock.service`，使用板载硬件时钟 `rk808-rtc`。
6. **启动诊断与 USB 网卡**：
   - `tyc4a-boot-diag.service`：启动时将存储、DRM/eDP/Panfrost、网络、I2C 电源芯片寄存器与 `dmesg` 记录至 `/boot/tyc4a-boot-diag.log`（保留上一轮日志为 `.prev.log`）。
   - 为热插拔 USB 网卡（`enx*`/`eth*`/`usb*`）配置 `NetworkManager` 与 `systemd-networkd` 自动 DHCP。
7. **首次引导与可选本地配置**：
   - 默认构建沿用 Armbian 标准首次引导流程（`root` / `1234`），不预置任何 SSH 密钥或 Wi-Fi 配置。
   - 如本地构建需要在 `local/secrets/` 放置 `.local-ssh.pub` 或 `.local-wifi.env`，`build-armbian.sh` 会以 `0600` 权限同步供 `customize-image.sh` 注入。

## 3. 可选工具：注入 Vendor Storage

即使镜像中 `LBA 7168~7679` 留空，也不会影响系统启动、Wi-Fi、蓝牙或日常使用。仅当用户备份了自身设备的 256 KiB Vendor Storage（含出厂序列号与 MAC 地址）并希望写入新镜像时，可运行 [inject-vendor-storage.sh](inject-vendor-storage.sh)：

```bash
./armbian/overlay/inject-vendor-storage.sh \
  --vendor <your-vendor-storage.bin> \
  <path/to/Armbian_*.img> \
  /tmp/tyc4a-armbian-flash.img
```

脚本会拒绝操作块设备、拒绝覆写任何 `.bin` 或 `local/device-backup/` 下的备份文件，并在写入后校验目标切片的 SHA-256。
