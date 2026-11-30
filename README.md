# tyc4a-armbian

面向中国电信天翼云笔电 TYC4A（RK3568B2 / 朝歌 Z97A / RH218 V01）的 Armbian 板级支持工程，基于上游 `armbian/build`（Rockchip `vendor` 6.1 LTS 内核）构建支持 Panfrost 开源 GPU 加速的 Debian 13（`trixie`）系统。

## 硬件支持

| 子系统 | 硬件规格 | 适配说明 |
| :--- | :--- | :--- |
| SoC | 瑞芯微 RK3568B2（四核 Cortex-A55） | 标准 `rk3568` 设备树与主线 U-Boot `v2026.01`（分段写入 `idbloader.img` 与 `u-boot.itb`） |
| 内存 | 4GB LPDDR4X（`RS1G32LO4D2BDS-53BT`） | 双通道 CS=2，使用 `rk3568_ddr_1560MHz_v1.18.bin` |
| 存储 | 32GB eMMC 5.1 | `sdhci@fe310000` |
| 显示 | 京东方 14 英寸 1080P eDP（`NV140FHM-N43`）与 HDMI | `edp@fe0c0000` 与 PWM 背光控制（`brightnessctl`） |
| GPU | Mali-G52 | 启用开源 `Panfrost` 驱动与 Mesa OpenGL ES 3.1 / OpenGL 3.1 |
| VPU | Rockchip MPP / RGA / IEP | 启用硬件编解码（`rkvdec`/`rkvenc`/`vdpu`/`vepu`）与标准 udev `uaccess` 权限 |
| Type-C 与充电 | `HUSB311BLA`（`5-004e`）与 `SC8886S`（`5-006b`） | 单 Type-C 口同时承担 20V PD 供电与 OTG 数据，附带事件驱动充电指示灯守护 |
| 电源与时钟 | `RK809-5`（`0-0020`）与 `CW2015`（`5-0062`） | 支持电量计电池曲线与板载 `rk808-rtc` 硬件时钟 |
| 音频 | `RK809-5` 编解码器 | PipeWire + ALSA，首次启动自动将默认输出路径设为内置扬声器（`SPK`），通过 UCM2 Jack 检测隐藏未接入的 HDMI 输出 |
| 无线与蓝牙 | `RTL8822CS`（SDIO Wi-Fi 与 UART 蓝牙） | Wi-Fi 运行于 1.8V SDR104，固件位于 [firmware/](firmware/) |

## 相对上游的新增与修复

本工程严格基于官方 `armbian/build`（`rk35xx` / `vendor` 6.1 内核）与 Debian 13（`trixie`）构建，仅针对 TYC4A 硬件添加以下最小化增量与根因修复：

- **板级配置与引导**（[tyc4a.conf](armbian/board/tyc4a.conf)）：使用主线 U-Boot `v2026.01`，分段写入 `idbloader.img` 与 `u-boot.itb`，自动保护 eMMC `LBA 7168` Vendor Storage 区域；启用 `BSPFREEZE="yes"` 自动锁定自编内核、DTB、U-Boot 与板级固件包，防止 `apt upgrade` 覆盖自定义修改或删除 `rk3568-tyc4a.dtb`。
- **设备树适配**（[rk3568-tyc4a.dts](armbian/dts/rk3568-tyc4a.dts)）：
  - VOP2 将 eDP/HDMI 硬件光标窗口分配至支持线性格式的 `ESMART0`/`ESMART1`，使 Wayland/Mutter 原生启用硬件光标；并为 `panel_edp` 显式声明 eDP `connector-type`；
  - 补全 `HUSB311` 与 `u2phy0_otg` 的标准 OF graph 连接；
  - 为固定 1.8V 的 `VCCIO4` Wi-Fi SDIO 总线配置 `vqmmc-supply` 与 `sd-uhs-sdr104`；
  - 启用 `IEP` 硬件图像处理单元，移除冗余的裸 `bt-sco` 声卡，并将 `hdmi_sound` 切换为支持 HPD Jack 检测的 `rockchip,hdmi`。
- **内核配置增量**（[tyc4a-vendor-6.1.fragment](armbian/kernel-config/tyc4a-vendor-6.1.fragment)）：仅声明 12 项与上游默认不同的配置，启用 `Panfrost` 与默认 `schedutil` 调频策略，禁用闭源 Mali 与板卡不存在的 `RK817` 充放电驱动。
- **上游风格内核补丁**（[armbian/patches/](armbian/patches/)）：
  - `0001-Bluetooth-hci_h5-disable-runtime-wakeup-for-rtl8822cs.patch`：禁用 `RTL8822CS` 在 6 秒空闲后触发的 `serdev` 运行时休眠；
  - `0002-mmc-sdio-skip-cmd11-when-already-1v8.patch`：信号轨固定 1.8V 时跳过冗余 `CMD11` 电压切换，稳定进入 SDIO SDR104；
  - `0003-mfd-rk808-guard-rk817-slppin-poweroff-without-pinctrl.patch`：在未配置 `pinctrl` 关机引脚时跳过无条件 `SLPPIN_DN_FUN` 写操作并重试 `pm_shutdown()`，修复特定序列下关机异常与 `PMIC_SLEEP` 误拉低问题。
- **最小化覆盖层**（[armbian/overlay/](armbian/overlay/)）：无线固件、VPU/DMA-BUF 标准 udev 规则（`60-media.rules`）、HDMI UCM2 配置（`rockchip-hdmi0`）、事件驱动充电灯守护与首次启动扬声器初始化。

## 目录结构

```text
tyc4a-armbian/
├── README.md                  # 项目说明、硬件支持与构建刷机指南
├── armbian/
│   ├── board/tyc4a.conf       # Armbian 板级配置与 U-Boot 定义
│   ├── dts/rk3568-tyc4a.dts   # RK3568B2 板级设备树
│   ├── kernel-config/         # vendor 6.1 内核配置片段
│   ├── patches/               # vendor 6.1 内核补丁
│   └── overlay/               # 镜像定制脚本、rootfs 覆盖层与可选 Vendor Storage 注入工具
├── firmware/                  # RTL8822CS Wi-Fi（rtw88）与蓝牙（rtl_bt）固件
├── recovery/                  # 通用 Maskrom 引导 Loader
└── scripts/                   # 构建入口、免拆机进 Maskrom 与 rkdeveloptool 安装脚本
```

`local/` 目录已加入 `.gitignore`，用于存放本机备份或可选本地构建配置，不纳入版本控制；公开发行构建默认不注入 `local/secrets/` 中的任何私钥或 Wi-Fi 凭据。

## 获取预构建镜像

可在 GitHub [Releases](https://github.com/taitide-labs/tyc4a-armbian/releases) 页面直接下载由 GitHub Actions 原生 ARM64 环境自动构建的两个版本镜像：

- `Armbian_*_Tyc4a_trixie_vendor_*_gnome_desktop.img.zst`：GNOME 48 中文桌面版（开箱即用，含 Firefox ESR + Rockchip MPP 硬件解码）
- `Armbian_*_Tyc4a_trixie_vendor_*.img.zst`：基础命令行版（无桌面）

所有正式发布的镜像均附带 `SHA256SUMS.txt` 与 GitHub SLSA Build Provenance 溯源签名，下载后可执行以下命令校验完整性与构建来源：

```bash
sha256sum -c SHA256SUMS.txt --ignore-missing
gh attestation verify <Armbian_*.img.zst> --repo taitide-labs/tyc4a-armbian
```

## 构建镜像

[build-armbian.sh](scripts/build-armbian.sh) 支持在 **Ubuntu 24.04 Linux 原生环境**（`--native`，Linux 宿主机默认启用）或 **macOS 上的 OrbStack ARM64 Linux 虚拟机**中将板级配置与固件同步至上游 `armbian/build/userpatches/` 并执行构建。

### 1. 基础镜像（无桌面）

默认命令构建不含桌面环境的基础镜像：

```bash
./scripts/build-armbian.sh
```

基础镜像已集成完整的硬件驱动、外设固件与系统调优：

- **图形与基础工具**：Mesa Panfrost DRI 驱动、`RTL8822CS` 固件、`brightnessctl`、`i2c-tools`、`bluez`。
- **单 Type-C 与电源守护**：基于 uevent 监听的 `charge-led.service`（维护充电指示灯）。
- **音频栈**：`pipewire`、`wireplumber`、`pipewire-pulse`、`pipewire-alsa`、`alsa-utils`、`alsa-ucm-conf`，以及首次启动将 `RK809` 默认路径设为 `SPK` 的 `tyc4a-audio-init.service`。
- **4GB 内存与时钟调优**：ZRAM 配置为 100% 物理内存容量（约 3.8 GiB），屏蔽 `fake-hwclock` 以使用硬件 `rk808-rtc`。
- **首次启动配置**：保留 Armbian 标准初始化流程（默认账户 `root` / `1234`），支持通过串口、SSH 或外接网卡完成初始化。

### 2. GNOME 48 中文桌面版

传入 `--desktop`（默认即 `gnome`）或显式指定 `--desktop gnome`，在基础镜像之上打包 Debian 13 GNOME 48 中文桌面：

```bash
./scripts/build-armbian.sh --desktop gnome
```

桌面版默认预置以下体验（不含冗余办公套件）：

- **中文、时区与软件源**：默认系统语言 `zh_CN.UTF-8`（同步写入 `/etc/locale.conf`，同时生成 `en_US.UTF-8`），默认时区 `Asia/Shanghai`，预装 `fonts-noto-cjk` 与 `fonts-noto-color-emoji`；Debian 与 Armbian 软件源默认配置为清华 TUNA 镜像。
- **桌面与浏览器**：完整安装 `gnome-core`（含 `cups-pk-helper`）、`gnome-shell-extension-dashtodock` 以及中文版 Firefox ESR（`firefox-esr` + `firefox-esr-l10n-zh-cn`），预装基于 Rockchip MPP 的 `rockchip-vaapi`（`v1.0.12`）与 Wayland VA-API 配置，启用 H.264/HEVC/VP9 硬件解码与 DMABUF 零拷贝渲染；移除 Armbian 强制浏览器主页策略，并禁用 `gnome-software` 后台常驻自启（仍可手动打开）。
- **首次引导与桌面默认交互**：禁用 `armbian-firstrun-gui`，首次开机由 GDM3 直接启动原生中文 `gnome-initial-setup`（通过 `vendor.conf` 与 OOBE 隔离 dconf 锁保护系统输入源）；通过系统级 dconf 预设 IBus 智能拼音优先（`ibus-libpinyin`）、底部常驻 Dock（点击已打开图标最小化/恢复）、窗口最小化/最大化/关闭按钮、触控板轻点与顶部栏电量百分比，所有配置不绑定具体用户且保留用户可修改性。

> 如需本地开发自动注入 SSH 公钥与 Wi-Fi（`local/secrets/`），须显式传入 `--local-secrets`；正常公开发行构建保持 `--clean-release`（默认）即可。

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

若设备当前已运行 Linux 且通过支持数据传输的 Type-C 线连接宿主机，可使用 [enter-maskrom.sh](scripts/enter-maskrom.sh) 免拆机进入 Maskrom（会清零 eMMC `LBA 64` 引导头并重启，刷入新镜像前无法回到旧系统）：

```bash
./scripts/enter-maskrom.sh [ssh-host]
```

设备进入 Maskrom 模式后，将构建输出的镜像解压并使用 [tyc4a-rk3568-maskrom-loader.bin](recovery/tyc4a-rk3568-maskrom-loader.bin) 写入整盘镜像：

```bash
rkdeveloptool ld
rkdeveloptool db recovery/tyc4a-rk3568-maskrom-loader.bin
sleep 6
rkdeveloptool ld
rkdeveloptool wl 0 <path/to/Armbian_*.img>
rkdeveloptool rd
```

关于镜像定制钩子与覆盖层文件的详细说明，请参阅 [armbian/overlay/README.md](armbian/overlay/README.md)。

## 贡献与安全

请参阅 [贡献指南](CONTRIBUTING.md) 与 [安全政策](SECURITY.md)。

## 许可证

- 本仓库中的板级配置、构建脚本、覆盖层脚本与内核补丁采用 [GPL-2.0-or-later](LICENSE) 协议开源；设备树 [rk3568-tyc4a.dts](armbian/dts/rk3568-tyc4a.dts) 采用 `GPL-2.0+ OR MIT` 双重许可。
- [firmware/](firmware/) 中的无线/蓝牙固件与 [recovery/](recovery/) 中的 Maskrom 引导 Loader 为硬件厂商可再分发二进制固件（redistributable vendor blobs），受其各自原始固件许可条款约束。
