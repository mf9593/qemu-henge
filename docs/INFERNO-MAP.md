# Inferno/vphone 的优化清单 → henge 对照（按本仓库 vendored 引擎逐条核对）

对象：`accel/henge/engine/`（vendored WindowsiOS `0071d69`）编译出的 qodroid
`qemu-system-aarch64`。行号指引擎源码。

| Inferno/vphone 优化 | henge 是否已有 | 源码落点 | 说明 |
|---|---|---|---|
| Native FP（guest 向量 FP 落宿主 FPU） | **已有** | `host/enter_elf.S` 恢复/保存 `q0–q31` 到宿主 V 寄存器；`core/classify.c` 把 SIMD/FP 归为 `HV_INSN_COPY` 原样发射 | 没有“软 FP”路径可删 |
| ASID 化 TLB / 分支缓存（切换不整刷） | **已有** | `core/mmu.c` `current_asid` / `asid_cid` / `hv_ijc_switch` / `hv_tlb_stash_drop`；`cpu.h` 每 ASID 暂存 106 项 | 另外 `kpti=off` 已把切换从 33.6K/s 降到 ~200/s，这条不再是热点 |
| 跳转缓存跨刷新保留 + 页内索引 | **基本已有** | `core/mmu.c` `hv_ijc_*`（salt/ASID 键）；`translate.c` 内联 IJC 查找；`HV_IJC_BITS 18`（`cpu.h`，2^18 项） | 残余是 `dead salt` 填充 70–130K/s；条件分支 miss **0/s**，只有 RET/BR ~12K/s |
| 跨页直接链 | **已有** | `core/dispatch.c` `chain()` / `xchained`；`translate.c` `cross_addend()` | 统计：chained to other pages 24–37K/s |
| 16 KiB 目标页 + 范围刷新 | **一半** | `cpu.h` `HV_TLB_PAGE_BITS 12`（可编 14）；`mmu.c` 有 range 刷新 | 需要 16 KiB 页的 guest 内核；当前内核是 4 KiB 页 |
| softmmu 内联 TLB（≥1024 项、每次访存省 2 条） | **已有且更大** | `translate.c` `translate_mem_impl` 内联检查；`cpu.h` `HV_TLB_BITS 14` = **16384 项/EL** | 实测快路径 10 个宿主字/访存（索引+tag+检查+addend+访存） |
| PGO / ThinLTO | **ThinLTO 已 A/B，无显著差异** | 构建：`-O2 -g`、`b_lto=false`；另编过 ThinLTO 版（`-Db_lto=true -Db_lto_mode=thin`） | 见下方实测；PGO 仍未做（需真机训练） |

## 实测 profile（`HV_STATS`，qcom-oryon / 4 vCPU / sysbench 4 线程）

```
entries 0.34M/s: chain fill 74% ... conditional 分支 IJC miss 0/s
tlb misses 29K/s（占访存 ~0.05%）
process switches 33.6K/s（KPTI；kpti=off 后 ~200/s）
inline words per insn 5.45: memory 37%x10.0 branch 17%x5.7 copy 34%x1.1
```

所以 Inferno 那套“间接分支查找占 1/3、softmmu 填充占 15–25%”的分布**不直接适用**：
henge 的链式跳转/IJC 已经吸收了分支流量，TLB 也远大于 1024 项。

## ThinLTO A/B（2026-12-12，v8.2/a76 基座，其余相同）

ABABAB，每轮降到 ~45°C 起测，`sysbench cpu --cpu-max-prime=20000 --threads=4 --time=60`：

| 轮 | 非 LTO（`eb651c64`） | ThinLTO（`5a62121c`） | 起温→终温 |
|---|---|---|---|
| 1 | 4328 | 5253 | 43.8→80.3 / 44.9→58.8 |
| 2 | 4730 / 5317（重测） | 4026（起温 50.7，废弃）/ 5317 | 44.2→63.4 / 44.6→65.7 |
| 3 | **6602** | **6525** | **44.6→71.5 / 44.6→71.5** |

- 唯一热轨迹完全一致的一对（第 3 轮，均 44.6→71.5）：6602 vs 6525，差 −1.2%，在噪声内。
- 前两轮的差异被温度/后台干扰吞掉（同一二进制 A 自己就 4328→6602）；60s 持续负载
  在这台机器上单次不可信。
- 结论：**ThinLTO 无可测收益**，二进制反而大 7%（39.3MB vs 36.8MB），不采用。

## 统计口径：`chain fill 74%` 是什么

`dispatch.c` 里 `why[]` 在每个 **dispatcher 迭代** 记一次，打印的是
`RATE(why[k]) / tot`（`tot` 为六项之和），是**入口次数构成**，不是时间占比；而且
直接链上的块根本不经过 dispatcher，**不在分母里**。所以 74% 只说明“进 dispatcher
的入口里 74% 是链填充”，不代表 74% 的时间在重建链。绝对量 0.34M/s × 74% ≈ 250K/s，
按每次 100–300ns 估算也只有单核个位数百分比——不是大头，大头仍是每条访存 10 字。

## 结论

- 7 条里 **5 条 henge 已经有**，1 条需要换 guest 内核页大小，1 条（LTO/PGO）没试。
- Inferno 是 QEMU TCG 的 fork，不能直接拉分支；逐条移植到 henge 的收益也不会等于
  它在 TCG 上的数字。
- 唯一低风险可试的构建项：`meson -Db_lto=true`（ThinLTO）再编一版做 A/B；
  PGO 需要在手机上跑 `-fprofile-generate` 训练再回编，成本高、收益个位数。
