# tyc4a-armbian

面向中国电信天翼云笔电 TYC4A（RK3568B2 / 朝歌 Z97A / RH218 V01）的 Armbian 板级支持工程，基于上游 `armbian/build`（Rockchip `vendor` 6.1 LTS 内核）构建支持 Panfrost 开源 GPU 加速的 Debian 13（`trixie`）系统。

## 硬件支持

| 子系统 | 硬件规格 | 适配说明 |
| :--- | :--- | :--- |
| SoC | 瑞芯微 RK3568B2（四核 Cortex-A55） | 标准 `rk3568` 设备树与主线 U-Boot `v2026.01`（分段写入 `idbloader.img` 与 `u-boot.itb`） |
| 内存 | 4GB LPDDR4X（`RS1G32LO4D2BDS-53BT`） | 双通道 CS=2，使用 `rk3568_ddr_1560MHz_v1.18.bin` |
| 存储 | 32GB eMMC 5.1 | `sdhci@fe310000`（HS200） |
| 显示 | 京东方 14 英寸 1080P eDP（`NV140FHM-N43`）与 HDMI | `edp@fe0c0000` 与 PWM 背光控制（`brightnessctl`） |
| GPU | Mali-G52 | 启用开源 `Panfrost` 驱动与 Mesa OpenGL ES 3.1 / OpenGL 3.1 |
| Type-C 与充电 | `HUSB311BLA`（`5-004e`）与 `SC8886S`（`5-006b`） | 单 Type-C 口同时承担 PD 供电与 OTG 数据，附带电源角色修正与充电指示灯守护 |
| 电源与时钟 | `RK809-5`（`0-0020`）与 `CW2015`（`5-0062`） | 支持电量计电池曲线与板载 `rk808-rtc` 硬件时钟 |
| 音频 | `RK809-5` 编解码器 | PipeWire + ALSA，首次启动自动将默认输出路径设为内置扬声器（`SPK`） |
| 无线与蓝牙 | `RTL8822CS`（SDIO Wi-Fi 与 UART 蓝牙） | 固件位于 [firmware/](firmware/) |

## 目录结构

```text
tyc4a-armbian/
├── README.md                  # 项目说明、硬件支持与构建刷机指南
├── armbian/
│   ├── board/tyc4a.conf       # Armbian 板级配置与 U-Boot 定义
│   ├── dts/rk3568-tyc4a.dts   # RK3568B2 板级设备树
│   ├── kernel-config/         # vendor 6.1 内核配置片段
│   └── overlay/               # 镜像定制脚本、rootfs 覆盖层与可选 Vendor Storage 注入工具
├── firmware/                  # RTL8822CS Wi-Fi（rtw88）与蓝牙（rtl_bt）固件
├── recovery/                  # 通用 Maskrom 引导 Loader
└── scripts/                   # 构建入口与 rkdeveloptool 安装脚本
```

`local/` 目录已加入 `.gitignore`，用于存放本机备份或可选本地构建配置，不纳入版本控制。

## 构建镜像

[build-armbian.sh](scripts/build-armbian.sh) 通过 macOS 上的 OrbStack Linux 虚拟机（Ubuntu 24.04 ARM64）将板级配置与固件同步至上游 `armbian/build/userpatches/` 并执行构建。

### 1. 构建基础镜像

默认命令构建不含桌面环境的基础镜像：

```bash
./scripts/build-armbian.sh
```

基础镜像已集成完整的硬件驱动、外设固件与系统调优：

- **图形与基础工具**：Mesa Panfrost DRI 驱动、`RTL8822CS` 固件、`brightnessctl`、`i2c-tools`、`bluez`。
- **单 Type-C 电源与角色管理**：`charge-led.service`（维护充电指示灯与 `SC8886S` 输入/充电电流）与 `typec-rebind.service`（纠正 `HUSB311` 启动时的角色误判）。
- **音频栈**：`pipewire`、`wireplumber`、`pipewire-pulse`、`pipewire-alsa`、`alsa-utils`，以及在首次启动时将 `RK809` 默认路径设为 `SPK` 的 `tyc4a-audio-init.service`。
- **4GB 内存与时钟调优**：ZRAM 配置为 100% 物理内存容量（约 3.8 GiB，`lzo-rle` 压缩、`vm.swappiness=120`、`vm.page-cluster=0`），屏蔽 `fake-hwclock` 以使用硬件 `rk808-rtc`。
- **首次启动配置**：保留 Armbian 标准初始化流程（默认账户 `root` / `1234`），支持通过 `armbian-config`、`nmtui` 或热插拔 USB 网卡进行初始化。

### 2. 构建桌面版

如需在基础镜像之上直接打包桌面环境（例如 GNOME 桌面版），传入 `--desktop` 参数：

```bash
./scripts/build-armbian.sh --desktop gnome
```

也可先刷入基础镜像，进入系统后再按需安装桌面软件包。

## 刷机指南

### 1. 准备烧录工具

在 macOS 上可通过 [install-rkdeveloptool.sh](scripts/install-rkdeveloptool.sh) 从官方仓库编译安装 `rkdeveloptool` 至 `~/.local/bin/rkdeveloptool`：

```bash
./scripts/install-rkdeveloptool.sh
```

### 2. （可选）注入出厂 Vendor Storage

即使 eMMC 的 `LBA 7168~7679`（256 KiB Vendor Storage）保持空白或全零，也**不会影响**系统的正常启动、Wi-Fi、蓝牙或任何日常功能。

如果你此前已备份过本机出厂 Vendor Storage 且希望保留原厂序列号与板载 MAC，可在刷机前使用 [inject-vendor-storage.sh](armbian/overlay/inject-vendor-storage.sh) 将其写入镜像副本：

```bash
./armbian/overlay/inject-vendor-storage.sh \
  --vendor <your-vendor-storage.bin> \
  <path/to/Armbian_*.img> \
  /tmp/tyc4a-armbian-flash.img
```

若备份文件放置在 `local/device-backup/tyc4a_stock_vendor_storage.bin`，脚本会自动识别，无需显式指定 `--vendor`。

### 3. 通过 Maskrom 写入 eMMC

将构建输出的镜像解压后，让设备进入 Maskrom 模式并使用 [tyc4a-rk3568-maskrom-loader.bin](recovery/tyc4a-rk3568-maskrom-loader.bin) 写入整盘镜像：

```bash
rkdeveloptool ld
rkdeveloptool db recovery/tyc4a-rk3568-maskrom-loader.bin
sleep 6
rkdeveloptool ld
rkdeveloptool wl 0 <path/to/Armbian_*.img>
rkdeveloptool rd
```

关于镜像定制钩子与覆盖层文件的详细说明，请参阅 [armbian/overlay/README.md](armbian/overlay/README.md)。
