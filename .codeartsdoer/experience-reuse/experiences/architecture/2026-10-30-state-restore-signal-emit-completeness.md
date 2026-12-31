---
id: 2026-10-30-state-restore-signal-emit-completeness
title: 状态恢复（读档/反序列化）后必须 emit 全部相关信号——否则已 connect 的 UI 不刷新
category: architecture
nature: pitfall
created_at: 2026-10-30T17:32:24
updated_at: 2026-10-30T17:32:24
tags: [signal-emit, state-restore, deserialization, ui-refresh, godot]
keywords: [apply_game_data, load_game, state-restore, signal-emit, ui-stale, deserialization, exp_changed, level_changed, attribute_points_changed, restore-completeness, signal-driven-ui, read-save]
problem_patterns: [state-restore-direct-field-write-without-emit, restore-path-bypasses-signal-channel, partial-emit-on-deserialization]
source_sessions: [ses_e74337a64fferR1xOP1dyFyBps]
project: card
severity: high
quality_score: 84
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-06-godot-signal-defined-but-unconnected-feedback-gap
  - 2026-10-30-database-autoload-singleton-reuse
  - 2026-10-30-dead-code-unified-entry-bypassed-signal-lost
---

# 状态恢复（读档/反序列化）后必须 emit 全部相关信号——否则已 connect 的 UI 不刷新

## Scenario

在信号驱动的游戏架构中，UI 通过 `signal.connect(callback)` 监听数据层变更来刷新显示。正常运行时，每次字段变更都伴随对应信号 emit，UI 实时更新。但存在一条容易被遗漏的路径：**状态恢复**——读档（`load_game` → `apply_game_data`）、场景重建、反序列化。恢复代码通常**批量直接写字段**（`player_max_hp = saved.max_hp`），而不逐字段 emit 对应信号。结果：数据已恢复，但 UI 仍显示旧值，直到下一次触发某信号才被动刷新——用户可见的"读档后经验条/等级显示陈旧"类 bug。

本场景与"信号定义但未 connect"是互补问题：
- `2026-10-06-godot-signal-defined-but-unconnected-feedback-gap`：通道没建（connect 缺失）。
- 本经验：通道建了，但**恢复路径不走通道**（emit 缺失）。

典型触发条件：
- 有存档/读档或任何"批量恢复状态"的入口。
- 数据层为每个字段定义了 `X_changed` 信号，UI 已 connect。
- 恢复代码逐字段赋值后只 emit 了**部分**信号（漏掉几个），或完全不 emit。

## Key Signals

1. **读档后部分 UI 陈旧**：读档后血量/金币显示正确（emit 了），但经验条/等级/属性点显示旧值（漏 emit）——"部分刷新、部分陈旧"是最强信号。
2. **恢复方法内字段赋值无对应 emit**：`apply_game_data()` 中 `player_exp = ...; player_level = ...` 后无 `exp_changed.emit` / `level_changed.emit`。
3. **信号清单与恢复字段不对齐**：数据层定义了 N 个 `X_changed` 信号，恢复方法只 emit 了 M < N 个。
4. **手动触发后才刷新**：读档后点一下"加点"或打一场战斗，陈旧 UI 才突然跳到正确值——说明恢复时漏 emit，后续操作恰好补 emit。

## Essence

**核心张力**：信号驱动架构要求"字段变更必 emit"以保证 UI 一致。正常运行路径（单字段变更方法）天然满足，因为每个 setter 内都 emit。但状态恢复是**批量直接写字段**，绕过了所有 setter，因此也绕过了所有 emit。恢复代码作者容易只 emit "显眼"的信号（血量、金币）而漏掉"次要"的（经验、等级、属性点），因为恢复代码是按"我觉得哪些需要通知 UI"写的，而非按"信号清单逐一对齐"写的。

**决策规则**：状态恢复入口必须对**数据层定义的每一个 `X_changed` 信号**，在恢复对应字段后 emit 它。即：恢复代码的 emit 集合 = 信号定义集合。不应凭直觉挑选子集。

被否决的替代方案：
1. **恢复后调 `initialize_new_run()` 再覆写**：会先重置再恢复，中间态可能触发多余信号，且逻辑绕。
2. **UI 主动全量拉取而非等信号**：恢复后 UI 主动读一次所有字段刷新。可行但破坏"信号驱动"单一性，UI 需同时支持"信号刷新"和"主动拉取"两套路径，维护成本高。
3. **统一 `state_restored` 信号通知 UI 全量刷新**：可行且简洁，但要求所有 UI 监听该信号并实现全量刷新回调——适合字段多的场景。

## Approach

1. **列出信号清单**：`grep "^signal " <数据层脚本>` 得到全部 `X_changed` 信号定义。
2. **列出恢复方法中的 emit**：`grep "\.emit(" <恢复方法>` 得到实际 emit 的信号。
3. **对齐差集**：信号清单 − 实际 emit = 漏 emit 的信号。差集非空即 bug。
4. **补齐 emit**：在恢复方法末尾，对每个漏掉的信号 emit 一次（参数取恢复后的字段值）。
5. **验证**：读档后逐一确认每个 UI 元素显示正确值；或临时在恢复方法末尾打印信号清单与 emit 清单做 diff。
6. **建立检查清单**：在代码审查清单中加入"状态恢复入口必须 emit 全部 `X_changed` 信号"规则，防止回退。

## Faster Next Time

- **一行命令定位漏 emit**：`comm -23 <(grep "^signal " data.gd | sed 's/signal //;s/(.*//' | sort) <(grep "\.emit(" restore.gd | sed 's/.*\.\([a-z_]*\)\.emit.*/\1/' | sort)` 求信号定义与实际 emit 的差集。
- **"部分刷新部分陈旧"即本 bug**：读档后若部分 UI 正确、部分陈旧，几乎必然是恢复路径漏 emit——无需逐行读代码，直接对齐信号清单。
- **恢复入口审查优先级**：任何 `apply_*` / `restore_*` / `load_*` / `deserialize_*` 命名的方法，都是本 bug 高发区，审查时优先对齐信号清单。
- **字段数 = 信号数 = emit 数**：若数据层有 N 个可变字段且每个有对应信号，恢复方法应 emit 恰好 N 次（或用统一 `state_restored` 信号一次替代）。

## Applicability Boundaries

- **适用**：信号驱动 UI 架构 + 有状态恢复/读档/反序列化入口 + UI 已 connect 各字段信号。
- **不适用**：UI 采用主动轮询/全量拉取而非信号驱动（恢复后 UI 自然拉取最新值）；恢复后立即场景重建且新场景初始化时全量读取数据（新场景不依赖旧 UI 的信号刷新）；字段无对应信号（纯内部状态，UI 不显示）。
- **重新评估条件**：若字段数增长到 20+，逐字段 emit 代码冗长，应改为统一 `state_restored` 信号 + UI 全量刷新回调，降低维护成本。

## Evidence or Examples

本项目（Godot 卡牌游戏 `card`）的审查实例（本次会话 `ses_e74337a64fferR1xOP1dyFyBps`，未修复，仅定位）：

- **数据层信号清单**（`scripts/game_data.gd`）：`deck_changed`、`hp_changed`、`gold_changed`、`stats_changed`、`exp_changed`、`level_changed`、`attribute_points_changed` 共 7 个。
- **恢复方法**（`scripts/save_manager.gd` 的 `apply_game_data()`）：恢复后 emit 了 `deck_changed`、`hp_changed`、`gold_changed`、`stats_changed` 共 4 个，**漏 emit `exp_changed`、`level_changed`、`attribute_points_changed` 共 3 个**。
- **用户可见后果**：读档后经验条、等级显示、属性点显示不刷新，显示为读档前旧值，直到玩家进行一次升级/加点操作才被动刷新。
- **差集计算**：信号清单 7 − 实际 emit 4 = 漏 emit 3（`exp_changed` / `level_changed` / `attribute_points_changed`）。