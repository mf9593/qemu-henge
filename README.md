# qemu-henge

QEMU + **henge** 加速器在 **Android arm64（bionic）** 上交叉编译的**构建配方**。

henge 是一个 ARM64→ARM64 用户态指令翻译引擎（JIT，比 QEMU TCG 快 ~9–13×）。
本仓库**只包含把 henge 接到 QEMU 上游所需的桥接层与构建脚本**；**henge 翻译器引擎本体是第三方专有组件，不包含在此仓库**（见下方「闭源组件」）。

## 仓库内容

| 件 | 作用 |
|---|---|
| `apply.sh` | 把上游 QEMU 子模块 + `patches/` 生成可编译的 `work/src`（幂等） |
| `build.sh` | 唯一的 Android/bionic 交叉构建脚本（NDK，16KB 页对齐） |
| `patches/0003-henge-upstream-hooks.patch` | QEMU 上游钩子：`target/arm`、`hw/intc`(GIC)、`hw/arm/virt.c`、`system/`、`ui/`、`util/` 等，让 QEMU 的 CPU/中断/内存模型走 henge 引擎 |
| `patches/0004-libslirp-dns-env.patch` | libslirp：DNS 用环境变量覆盖（Android 无 `/etc/resolv.conf`） |
| `patches/0005-qodroid-platform.patch` | Android 平台层：**AAudio 音频后端**（`audio/aaudio.c` + audio/qapi 接线）、**memfd 显示后端**（`ui/memfd.c`、`system/vl.c`、`include/ui/console.h`，`QEMU_MEMFD_PORT` 直传脏矩形）、以及 bionic 构建修复（`block/file-posix.c`：无 `fallocate(3)` 包装、老 `STATX_DIOALIGN`） |

## 闭源组件（不在本仓库）

构建完整可用树还需要两块，均为第三方专有、**不在此公开仓库分发**：

| patch | 内容 | 状态 |
|---|---|---|
| `0001-henge-engine.patch` | henge 翻译器引擎本体（`accel/henge/engine/**`，JIT core / translate / dispatch / mmu / sysreg…） | **专有，需自行获取** |
| `0002-henge-accel.patch` | QEMU 侧 accel 胶水（`accel/henge/henge-*.c`、`include/system/henge-*.h`、meson/Kconfig 接线） | **专有，需自行获取** |

补齐 `0001`/`0002` 后，`./apply.sh` 即可生成完整 `work/src`。

## 从零复现

```bash
git submodule update --init src/qemu     # 上游 QEMU，钉在 v11.1.3（005c61c0ef）
./apply.sh                               # qemu/ + patches/ -> work/src
./build.sh --fresh                       # 产物 .../build-android/q-henge
```

`apply.sh` 会核对：上游 QEMU HEAD 必须等于钉住的 `005c61c0ef`（v11.1.3），且 patch 序列能干净应用。

## 环境

- 上游 QEMU **v11.1.3**（`005c61c0ef6f6ae615283440b4bb7be51b2c6ddd`）
- Android NDK（aarch64-linux-android，API 26+）
- 构建产物所有 `.so` **必须 16KB 页对齐**（Android 15+ 安装强制）

## 许可

- 桥接层 / 构建脚本 / `0003` `0004` `0005` patch：遵循上游 QEMU 的 **GPL v2**。
- **henge 引擎本体不在本仓库、也不受本仓库许可覆盖**，其权利归属原作者。
