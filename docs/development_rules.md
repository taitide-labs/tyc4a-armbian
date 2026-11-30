# 开发规范

## 仓库上下文

- 查看 `mise.toml` 了解已有命令网关；仅当需要修改校验规则时读取 `.config/` 下的配置细节，以避免浪费上下文。

## Linux 内核与板级规范

- 当修改内核补丁或设备树（`armbian/patches/`、`armbian/dts/`）时，遵循 Linux kernel coding style（`checkpatch.pl` 规范与制表符缩进）及 Devicetree Specification，补丁必须附带清晰的根因说明与 `Signed-off-by`（使用项目或 noreply 邮箱，避免暴露个人邮箱），以保证可上游化与长期可维护。
- 当编写构建脚本、Armbian Hook 或板级服务脚本（`scripts/`、`armbian/board/`、`armbian/overlay/`）时，启用严格模式（Bash 使用 `set -euo pipefail`，POSIX sh 使用 `set -eu`）并满足 `shellcheck` 零告警要求，避免硬编码宿主机路径或设备名称。
- 优先修复驱动、设备树或固件配置根因，而非引入开机轮询、固定延时或服务反复重启；内核配置片段（`armbian/kernel-config/`）仅保留与上游默认不同的最小增量。
- 避免编写复述代码行为的冗余注释；当存在硬件时序约束、引脚复用限制、已知芯片缺陷或不可逆存储边界（如 eMMC `LBA 7168` Vendor Storage 区域）时，应当添加简短注释说明原因。配置文件允许注释。
- 严禁将 Wi-Fi 凭据、SSH 密钥、设备序列号、MAC 地址或本机备份纳入版本控制，应当统一存放在已忽略的 `local/` 目录。

## 命令与协作规范

- 当需要引入新命令时，必须先接入 `mise` 或 `hk` 作为统一入口，保持静默执行并仅在异常时输出日志，以避免污染上下文；仅当命令属于本机一次性烧录或实机调试时独立执行。
- 当本次修改需要提交代码时，避免提前手动执行 `mise` 检查命令，应当交由 Git Hook 自动执行。
- 当开启不依赖未合入 PR 的新任务时，应当直接基于 `origin/main` 切新分支开发。
- 当新任务强依赖未合入的前置 PR 时，应当基于前置分支切新分支继续开发，仅在确认前置 PR 合入 `main` 后再执行 `git fetch -q origin main && git rebase --onto origin/main <前置分支>` 并推送。
- 当提交 PR 后仅需完成入队时，执行 `gh pr merge --auto && (gh pr checks --watch -i 30 --fail-fast > /dev/null 2>&1 || gh pr checks)` 后结束本轮任务，以抑制日志刷屏并避免阻塞等待队列合入。
- 执行 `git push`、`git fetch`、`git pull` 时附加 `-q`，避免对象压缩进度条刷屏上下文。
