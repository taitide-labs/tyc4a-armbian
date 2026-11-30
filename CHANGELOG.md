# Changelog

## [0.1.1](https://github.com/taitide-labs/tyc4a-armbian/compare/v0.1.0...v0.1.1) (2026-11-30)


### Bug Fixes

* **ci:** 修正 armbian/build 提交哈希并支持手动触发指定 tag 构建 ([#4](https://github.com/taitide-labs/tyc4a-armbian/issues/4)) ([4504aa7](https://github.com/taitide-labs/tyc4a-armbian/commit/4504aa74fe07fce2a8c69a7f7c463f2348b21b68))
* **ci:** 改用 IMAGE_VERSION 传递发版版本号以避免 base-files 依赖冲突 ([#7](https://github.com/taitide-labs/tyc4a-armbian/issues/7)) ([077608b](https://github.com/taitide-labs/tyc4a-armbian/commit/077608b30c356997e1f987b467fe467f7f4d30f6))


### Performance Improvements

* **ci:** 为发版流水线补充 git-bare 缓存并清理 customize-image 的 apt 列表 ([#8](https://github.com/taitide-labs/tyc4a-armbian/issues/8)) ([470cc5c](https://github.com/taitide-labs/tyc4a-armbian/commit/470cc5cd317db279285b2b96cfd44f048ebac74c))
* **ci:** 共享内核/U-Boot 产物并接入 ccache 缓存 ([#6](https://github.com/taitide-labs/tyc4a-armbian/issues/6)) ([6a54a71](https://github.com/taitide-labs/tyc4a-armbian/commit/6a54a71eb3ba616746af748e3583fbbdcee485c3))

## 0.1.0 (2026-11-30)


### Features

* add official Debian Dash-to-Dock (bottom fixed) for GNOME desktop ([6a46a42](https://github.com/taitide-labs/tyc4a-armbian/commit/6a46a42fc08fb1f517499d2db17681d748057c41))
* add scripts/enter-maskrom.sh for chassis-free Maskrom entry ([2f16c04](https://github.com/taitide-labs/tyc4a-armbian/commit/2f16c04e0c4e2bc506c3ae9c18198de1ea9c2a1d))
* **ci:** 引入 KitCode 模式工程治理与 ARM64 镜像发版流水线 ([#1](https://github.com/taitide-labs/tyc4a-armbian/issues/1)) ([57c579f](https://github.com/taitide-labs/tyc4a-armbian/commit/57c579fdea15f25bbc2a33628bdd739675e5efb1))
* configure TUNA APT mirror and student-friendly GNOME dconf defaults ([16b4a44](https://github.com/taitide-labs/tyc4a-armbian/commit/16b4a4400220d05c2263ad5398bc97a7fc5fcd38))
* **desktop:** switch to Firefox ESR with Rockchip MPP VA-API hardware decode ([8cdf9b5](https://github.com/taitide-labs/tyc4a-armbian/commit/8cdf9b5340dc76638b7051c39d637b6eaf78fb70))
* finalize clean dual-edition builds (base + GNOME 48 Chinese desktop) and docs ([f378593](https://github.com/taitide-labs/tyc4a-armbian/commit/f378593c9921b1e902f07321df3ddf7aed190873))


### Bug Fixes

* **board:** enable BSPFREEZE to prevent apt from overwriting custom kernel/DTB/firmware ([8c72d0f](https://github.com/taitide-labs/tyc4a-armbian/commit/8c72d0f30c9f36ceff1f00e2ff48394b67bb3139))
* **ci:** 移除发版工作流硬编码项目名并注入镜像版本号 ([#3](https://github.com/taitide-labs/tyc4a-armbian/issues/3)) ([44fd9bc](https://github.com/taitide-labs/tyc4a-armbian/commit/44fd9bcdc3f4dc766f61b9f3d1a6e7d15264bc88))
* **desktop:** also remove /etc/firefox/policies/policies.json ([e00e1ed](https://github.com/taitide-labs/tyc4a-armbian/commit/e00e1edc31cd07dddc2d0a690ff9b91569f0231e))
* **desktop:** force Panfrost DMABUF for Firefox VA-API, strip Armbian policy, and disable gnome-software autostart ([38260e2](https://github.com/taitide-labs/tyc4a-armbian/commit/38260e2a8bce466ab28acd8b56eaccecb2d79599))
* **desktop:** lock input-sources in OOBE profile so Pinyin stays default ([f19ad80](https://github.com/taitide-labs/tyc4a-armbian/commit/f19ad80e7611e04afe29908e7fe631a23e6918b4))
* **desktop:** skip OOBE keyboard page so default input source stays Chinese Pinyin ([25006f3](https://github.com/taitide-labs/tyc4a-armbian/commit/25006f36f4a67a15962d0442324a1665e5621167))
* **dts:** specify eDP connector-type on panel_edp to silence panel-simple warning ([f48e7a0](https://github.com/taitide-labs/tyc4a-armbian/commit/f48e7a06d6261eb2842ccaff773d29cdaecdeac4))
* enable WiFi SDIO SDR104, clean dead BT/HDMI audio, fix RTL8822CS BT config ([3aef7eb](https://github.com/taitide-labs/tyc4a-armbian/commit/3aef7eb827aa77a4c9b888a32e1408373d9f63f5))
* fix desktop zh_CN locale.conf, strip Armbian Chromium policies, use native GDM3 OOBE ([79c16bb](https://github.com/taitide-labs/tyc4a-armbian/commit/79c16bb8e31fb2fdacce7188a9f490fdcdcd902f))
* **kernel:** guard RK809/RK817 SLPPIN_DN_FUN writes without pinctrl ([088689e](https://github.com/taitide-labs/tyc4a-armbian/commit/088689e4f168542ff4984aaf23d38c05c889d149))
* link display-manager.service to gdm3.service for first-boot OOBE ([c058fd3](https://github.com/taitide-labs/tyc4a-armbian/commit/c058fd32dad5185bb1012a319319f942dc296e50))
* pass non-interactive dpkg conffile options during desktop apt install ([2c87103](https://github.com/taitide-labs/tyc4a-armbian/commit/2c8710389be573e1b29381a66c5bbda79b2975a3))
* root-cause DTS/kernel fixes (VOP2 cursor, Type-C graph, BT H5, IEP, schedutil) and overlay cleanup ([1e3e2e8](https://github.com/taitide-labs/tyc4a-armbian/commit/1e3e2e84eb13589434fa93310d32321701f4be6a))
