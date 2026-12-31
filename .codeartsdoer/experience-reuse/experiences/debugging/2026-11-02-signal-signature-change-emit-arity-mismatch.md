---
id: 2026-11-02-signal-signature-change-emit-arity-mismatch
title: 信号签名变更后 emit 调用点参数数量不匹配——编译器不报错须主动 grep 全部 emit/connect
category: debugging
nature: pitfall
created_at: 2026-11-02T20:13:47
updated_at: 2026-11-02T20:13:47
tags: [signal-signature-change, emit-arity-mismatch, compiler-silent, grep-verification, gdscript, refactor-residual]
keywords: [信号签名变更, emit参数不匹配, 信号参数数量, stats_changed, emit调用点, connect调用点, 编译器不报错, 运行时暴露, grep验证, 重构残留, GDScript信号, 信号arity]
problem_patterns: [信号参数数量改变后emit调用点未同步导致运行时错误, 重构信号签名时遗漏某个emit调用点, 信号定义改了但emit仍传旧参数数量编译通过运行时才崩]
source_sessions: [ses_e63e47f83ffeqCu3uoKXlZLzJw]
project: card-godot
severity: high
quality_score: 82
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-30-state-restore-signal-emit-completeness
  - 2026-10-06-godot-signal-defined-but-unconnected-feedback-gap
  - 2026-10-30-dead-code-unified-entry-bypassed-signal-lost
  - 2026-09-09-dead-code-removal-systematic-flow
---

# 信号签名变更后 emit 调用点参数数量不匹配——编译器不报错须主动 grep 全部 emit/connect

## Scenario

在信号驱动的架构中重构某特性的信号签名（如把 `stats_changed(strength, dexterity)` 改为 `stats_changed(strength)`——删掉一个参数），改完信号定义和"已知"的 emit 调用点后，编译通过、已测路径正常——看似完成。但项目中可能仍有**其他 emit 调用点**（如存档恢复路径 `save_manager.gd`）仍按旧参数数量 emit，编译器不报错（GDScript 信号 emit 参数数量不匹配是运行时错误，非编译期错误），直到该路径被触发时才崩溃。这种残留 emit 调用点在重构时容易遗漏，因为它常位于不常用路径（存档恢复、测试入口、事件回调）而非主流程。

与 `2026-10-30-state-restore-signal-emit-completeness` 的区别：那个经验是"恢复路径**漏 emit**"（emit 缺失）；本经验是"emit **参数数量不对**"（emit 存在但传参与新签名不匹配）——前者导致 UI 不刷新，后者导致运行时崩溃。

## Key Signals

- 刚改完某信号的参数数量（增/删参数），编译通过，主流程测试正常。
- 信号有多个 emit 调用点分布在不同文件（主流程 + 存档恢复 + 测试 + UI 回调），重构时只改了手头能看到的几个。
- 改完信号签名后未跑 `grep "signal_name.emit\|signal_name.connect"` 确认全部调用点已同步。
- 运行时在**不常用路径**（如读档、测试入口）触发该信号时崩溃，报参数数量相关错误——而主流程因已改过不暴露。
- 信号定义处参数数量与某 emit 调用点传参数量不一致（人工 grep 才发现）。

## Essence

GDScript 的信号参数数量检查是**运行时**的，不是编译期的。改信号签名（参数数量）后，编译器不会报"某处 emit 传参数量不匹配"——只有该 emit 被执行时才崩溃。因此信号签名变更属于"改一处需同步多处"的重构，必须主动 grep 全部 emit/connect 调用点逐一核对，不能依赖编译器兜底。

| 信号变更类型 | 编译器是否报错 | 残留调用点后果 |
|------------|--------------|--------------|
| 删参数（emit 仍传多参数） | 否 | 运行时 emit 处崩溃（参数过多） |
| 加参数（emit 仍传少参数） | 否 | 运行时 emit 处崩溃（参数不足）或 connect 回调收到默认值 |
| 改参数类型 | 否 | 运行时回调内类型错误 |

**关键判别**：信号签名变更 ≠ 局部修改，它是"一处定义 → N 处 emit + M 处 connect"的扇出修改。N+M 个调用点中任何一个未同步都会残留，编译器不报，须主动 grep。

## Approach

### 变更前：列举全部调用点

改信号签名前，grep 全部 emit 和 connect 调用点：

```bash
# 找全部 emit 调用点
grep -rn "<signal_name>.emit\|emit_signal(\"<signal_name>\"" scripts/
# 找全部 connect 调用点
grep -rn "<signal_name>.connect\|connect(\"<signal_name>\"" scripts/
```

列出清单：每个调用点的文件、行号、当前传参数量。这是变更的"同步检查表"。

### 变更中：同步修改全部调用点

1. 改信号定义（参数数量/类型）。
2. 逐个改 emit 调用点——按清单逐一核对，改完一个划掉一个。
3. 逐个改 connect 调用点的回调签名——回调函数的参数数量需与新信号签名匹配。

### 变更后：grep 确认零残留

```bash
# 确认无 emit 仍传旧参数数量（人工判读，grep 找出全部 emit 后逐一核对传参）
grep -rn "<signal_name>.emit" scripts/
# 确认无 connect 回调签名未同步（找全部 connect 后核对回调函数签名）
grep -rn "<signal_name>.connect" scripts/
```

若 emit 调用点传参数量与新签名不符 → 补改。若 connect 回调参数数量不符 → 补改回调签名。

### 验证：触发不常用路径

信号签名变更后，除主流程外，**主动触发含该信号的不常用路径**（存档恢复、测试入口、事件回调），确认不崩溃。编译通过 ≠ 这些路径安全。

## Faster Next Time

- **改信号参数数量后，立即 grep 全部 emit/connect 调用点**：`grep -rn "<signal>.emit\|<signal>.connect" scripts/`，逐一核对传参数量。这是信号签名变更的必做步骤，不能省。
- **信号调用点扇出越大风险越高**：信号有 ≥3 个 emit 调用点分布在不同文件 → 变更时极易遗漏某个，必须用 grep 清单逐一核对，不能靠记忆。
- **不常用路径的 emit 是高危残留点**：存档恢复（`save_manager.gd`）、测试入口、事件回调里的 emit 在重构时容易遗漏（不在主流程视线内），grep 时这些路径是重点检查对象。
- **"编译通过"对信号签名变更无保证**：GDScript 信号参数数量是运行时检查，编译期不报错。信号签名变更后必须运行时触发全部 emit 路径验证，不能只靠编译。
- **与 emit 缺失的区分**：emit 缺失（漏 emit）导致 UI 不刷新（见 `2026-10-30-state-restore-signal-emit-completeness`）；emit 参数数量不匹配导致运行时崩溃——症状不同，但 grep 验证方法相同（都是 grep 全部 emit 调用点）。

## Applicability Boundaries

- **适用**：GDScript（Godot 4）项目，信号签名变更（参数数量/类型改变），信号有多个 emit/connect 调用点分布在不同文件。
- **适用**：任何信号参数数量检查在运行时而非编译期的语言/框架（GDScript、Python 信号库等）。
- **不适用**：信号参数数量检查在编译期的语言（如 C++ Qt 信号在编译期检查参数数量，残留 emit 会被编译器报错）。
- **不适用**：信号只有一个 emit 调用点（无扇出，改完那个就完了）；或信号签名未变（只改信号语义/触发时机，参数数量不变）。
- **局限**：grep 找 emit/connect 调用点依赖文本匹配，若存在动态调用（如 `call("emit_signal", ...)` 或字符串拼接的信号名）会漏列。GDScript 中动态信号调用较少见，但需留意。
- **与相关经验的关系**：本经验是信号重构的**参数同步陷阱**，与 `2026-10-30-state-restore-signal-emit-completeness`（emit 缺失陷阱）和 `2026-10-06-godot-signal-defined-but-unconnected-feedback-gap`（connect 缺失陷阱）互补——三者分别覆盖信号生命周期的三个缺口：emit 参数不对、emit 漏调、connect 漏建。

## Evidence or Examples

项目 `card-godot`（Godot 4 / GDScript 卡牌游戏）删除 dexterity 特性时的实例（session `ses_e63e47f83ffeqCu3uoKXlZLzJw`）：

- **信号签名变更**：`stats_changed` 信号从 `stats_changed(strength: int, dexterity: int)` 改为 `stats_changed(strength: int)`（删掉 dexterity 参数，因 dexterity 特性被整体移除）。
- **已同步的调用点**：`game_data.gd` 内部的两处 `stats_changed.emit(player_strength)` 已改为单参数。
- **残留的调用点**：`save_manager.gd:194` 仍为 `GameData.stats_changed.emit(GameData.player_strength, GameData.player_dexterity)`（传 2 参数，但信号已改为 1 参数）。
- **编译器行为**：Godot `--headless --import` 编译检查**未报错**——GDScript 信号参数数量不匹配是运行时错误，编译期不检测。
- **发现方式**：通过 `grep -rn "stats_changed" scripts/` 主动搜索全部调用点时发现 `save_manager.gd:194` 仍传 2 参数，而非通过编译器或运行时崩溃。
- **残留原因**：`save_manager.gd` 的 `apply_game_data`（存档恢复路径）不在主流程视线内，重构时只改了 `game_data.gd` 内部的 emit，遗漏了 `save_manager.gd` 的 emit。
- **修复**：`save_manager.gd:194` 改为 `GameData.stats_changed.emit(GameData.player_strength)`。
- **教训**：信号签名变更后若未主动 grep 全部 emit 调用点，残留的 `save_manager.gd:194` 会在读档时崩溃（运行时才暴露），而编译检查无法发现。