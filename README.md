# qemu-henge

QEMU + **henge** 加速器在 **Android arm64（bionic）** 上交叉编译的**构建配方**。

henge 是一个 ARM64→ARM64 用户态指令翻译引擎（JIT）：guest 指令 1:1 在宿主 CPU 上执行，
不需要 KVM/EL2。本仓库包含把 henge 接到 QEMU 上游所需的**桥接层、引擎副本**和
**构建脚本**；引擎源自第三方 GPL-2.0 项目（见下方「第三方组件」）。

## 仓库内容

| 件 | 作用 |
|---|---|
| `apply.sh` | 把上游 QEMU 子模块 + `patches/` 生成可编译的 `work/src`（幂等） |
| `build.sh` | 唯一的 Android/bionic 交叉构建脚本（NDK，16KB 页对齐） |
| `patches/0001-henge-engine.patch` | henge 翻译器引擎本体（`accel/henge/engine/**`：JIT core / translate / dispatch / mmu / sysreg…）。**是上游的修改副本**，来源与改动记录见「第三方组件」 |
| `patches/0002-henge-accel.patch` | QEMU 侧 accel 胶水（`accel/henge/henge-*.c`、`include/system/henge-*.h`、meson/Kconfig 接线） |
| `patches/0003-henge-upstream-hooks.patch` | QEMU 上游钩子：`target/arm`、`hw/intc`(GIC)、`hw/arm/virt.c`、`system/`、`ui/`、`util/` 等，让 QEMU 的 CPU/中断/内存模型走 henge 引擎 |
| `patches/0004-libslirp-dns-env.patch` | libslirp：DNS 用环境变量覆盖（Android 无 `/etc/resolv.conf`） |
| `patches/0005-qodroid-platform.patch` | Android 平台层：**AAudio 音频后端**（`audio/aaudio.c` + audio/qapi 接线）、**memfd 显示后端**（`ui/memfd.c`、`system/vl.c`、`include/ui/console.h`，`QEMU_MEMFD_PORT` 直传脏矩形）、以及 bionic 构建修复（`block/file-posix.c`：无 `fallocate(3)` 包装、老 `STATX_DIOALIGN`） |
| `docs/INFERNO-MAP.md` | 逐条核对 Inferno/vphone 的 TCG 优化清单在本引擎里的对应实现与实测：哪些已有、哪些不适用（附 `HV_STATS` 数据与 ThinLTO A/B）。不是优化承诺，是"别再重跑这些实验"的记录 |

## 从零复现

```bash
git submodule update --init src/qemu     # 上游 QEMU，钉在 v11.1.3（005c61c0ef）
./apply.sh                               # qemu/ + patches/ -> work/src
./build.sh --fresh                       # 产物 .../build-android/q-henge
```

`apply.sh` 会核对：上游 QEMU HEAD 必须等于钉住的 `005c61c0ef`（v11.1.3），且 patch 序列能干净应用。

## 第三方组件

| 组件 | 许可证 | 说明 |
|---|---|---|
| QEMU v11.1.3（`005c61c0ef`） | GPL-2.0（少量文件 LGPL-2.1+） | 本仓库只发 patch，不分发 QEMU 源码树 |
| henge 引擎 | **GPL-2.0** | 上游 <https://github.com/ammaarreshi/WindowsiOS> @ `0071d69`；同源活跃项目 <https://github.com/Leviidev/Henge>。`0001` 是**修改过的副本**：`accel/henge/engine/local-edits.patch` 记录接 QEMU 的 8 个文件改动，后续本地工作（默认关闭的 AOT 翻译缓存 `HV_AOT_*`、若干测量计数器）也一并列出 |
| libslirp | BSD-3-Clause | 只改 DNS 读取方式（`0004`） |
| libvhost-user | GPL-2.0-or-later | `0003` 里的 henge 钩子 |

完整的版权/来源/改动说明见 [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md)。

## 许可

- 本仓库（桥接层、引擎副本、构建脚本、全部 patch）：**GPL-2.0**，全文见 [`LICENSE`](LICENSE)。
- henge 引擎的版权归上游作者；本副本的修改均已在上表与 `THIRD_PARTY_NOTICES.md` 中说明。
- `build.sh` 会把引擎链接进 `libqemu-system-aarch64.so`。**分发该二进制**时，
  GPL-2.0 的源码提供义务随二进制发生——请保证获取该二进制的人能拿到本仓库与钉住的 QEMU 版本。
