---
id: 2026-10-06-godot-signal-defined-but-unconnected-feedback-gap
title: Godot 信号已定义并 emit 但未 connect 导致 UI 反馈分支遗漏
category: architecture
nature: pitfall
created_at: 2026-10-06T21:09:34
updated_at: 2026-10-06T21:09:34
tags: [godot, signal, unconnected, feedback-gap, architecture]
keywords: [godot, signal, connect, emit, unconnected-signal, feedback-branch, missing-feedback, player-damaged, ui-feedback, pitfall]
problem_patterns: [signal-defined-but-not-connected, feedback-scattered-across-branches]
source_sessions: [ses_eeeb3d332ffemxEBX22oNApTkw]
project: card
severity: high
quality_score: 82
hit_count: 3
last_hit_at: 2026-11-02T14:59:26
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-06-godot-impact-feedback-tiered-by-damage-amount, 2026-10-06-godot-floating-damage-number-tween-pattern]
---

# Godot 信号已定义并 emit 但未 connect 导致 UI 反馈分支遗漏

## Scenario

在信号驱动的游戏架构中，数据层（如 `PlayerManager`）定义了细粒度事件信号（`player_damaged`、`player_healed`、`target_selected`），并在状态变更时 `emit`。控制层（如 `BattleController._connect_signals()`）负责把信号接到 UI 反馈。当某个信号被定义、被 emit，但**从未被 connect** 时，不会报错，也不会有任何运行时提示——反馈逻辑只能由开发者在每个调用分支手动补调用，分支一多必然遗漏。

本场景：玩家受击反馈。`PlayerManager` 定义了 `player_damaged(amount)`，`take_damage()` 内 emit；但 `BattleController._connect_signals()` 只连接了 `hp_changed/block_changed/player_died/counter_damage`，漏掉 `player_damaged`。结果受击飘字/动画只能散落在 `_perform_attack` 的每个分支手动调 `show_damage_number`，其中"玩家自我伤害"分支（`source is PlayerManager and target is PlayerManager`）只 `take_damage` 没有 `show_damage_number`，连飘字都没有。

## Key Signals

- 信号定义处有 `## [未连接]` 注释标记（开发者自己标注了未连接，但未推动修复）。
- `grep "<signal_name>.connect"` 在控制层无命中，但 `grep "signal <signal_name>"` 和 `grep "<signal_name>.emit"` 都有命中——定义与消费脱节。
- 某类反馈（如受击动画/飘字）在部分场景出现、在另一部分场景缺失，且缺失场景恰好是某个未走信号的分支。
- 对称实体（敌人）有完整反馈动画，本实体（玩家）缺失，且本实体走的是"分支手动调用"而非"信号统一入口"。

## Essence

**信号定义 + emit ≠ 反馈已接入。** Godot 信号未连接是静默失败：无报错、无日志、无运行时警告。当反馈逻辑不走信号而走"每个调用分支手动补调用"时，分支数 ≥ 3 后遗漏概率显著上升。正确架构是：数据层只 emit 信号，反馈逻辑只在控制层的信号回调里实现一次，所有分支只调数据层方法、不直接调 UI 反馈。这样反馈入口唯一，新增分支零成本。

被否决的替代方案：
1. **保留分支手动调用 + 加注释提醒**：分支数增长时注释无法阻止遗漏，治标不治本。
2. **在数据层 `take_damage` 内直接调 UI**：破坏数据/UI 分层，数据层需持有 UI 引用，测试与复用变难。

## Approach

1. **审计信号连接完整性**：对数据层每个 `signal X`，在控制层 `_connect_signals()` 中确认 `X.connect(...)` 存在。命令：`grep -n "signal " scripts/systems/player_manager.gd` 列出定义，逐一 `grep "<name>.connect" scripts/battle/battle_controller.gd` 验证。
2. **清理 `[未连接]` 标记**：凡标注 `## [未连接]` 的信号，要么连接、要么删除信号定义。不允许长期带标记存活。
3. **反馈逻辑收敛到信号回调**：把散落在各分支的 `show_damage_number` / 受击动画调用，统一搬到 `player_damaged` 回调里。各分支只调 `target.take_damage(...)`，不再手动调反馈。
4. **补回遗漏分支**：连接信号后，原本漏反馈的分支（如玩家自我伤害）自动获得反馈，无需逐分支补丁。
5. **对称性校验**：若敌人有 `_animate_damage`，玩家受击也应有等价动画；若一方走信号，另一方也应走信号，避免两套反馈路径。

## Faster Next Time

- 收到"某场景反馈缺失"报告时，第一步先 `grep "signal " <数据层>` + `grep "<signal>.connect" <控制层>`，30 秒内判定是否信号未连接，而非逐分支读代码找漏调。
- 任何带 `## [未连接]` 注释的信号都视为待修缺陷，不计入"已完成"。
- 评审新增 `take_damage` / `heal` 类调用分支时，检查它是否依赖"分支手动调反馈"——若是，标记为代码异味。
- 用对称实体（敌人 vs 玩家）做对照表，缺项一目了然。

## Applicability Boundaries

- 适用：信号驱动架构、数据/UI 分层的游戏或应用、反馈入口应唯一的场景（受击、治疗、获得格挡、升级、死亡等）。
- 不适用：一次性事件、信号本就只供外部观察无需内部反馈（如纯统计埋点）、反馈逻辑天然依赖调用上下文无法统一（如需区分"攻击造成"vs"环境造成"且反馈不同——此时可在信号参数里带 cause，仍走信号）。
- 重新评估条件：当某个信号需要按"伤害来源"分化多种反馈时，不要退回分支手动调用，而是把 cause 塞进信号参数，在唯一回调里 match cause。

## Evidence or Examples

- `scripts/systems/player_manager.gd:24` 定义 `signal player_damaged(amount)`，`:86` 在 `take_damage` 内 `player_damaged.emit(actual_damage)`；同文件 `:23`、`:25`、`:27` 多处 `## [未连接]` 标记。
- `scripts/battle/battle_controller.gd:45-60` `_connect_signals()` 连接了 `hp_changed/block_changed/player_died/counter_damage`，**未连接 `player_damaged` / `player_healed` / `target_selected`**。
- 漏反馈分支：`battle_controller.gd:347-348`（`source is PlayerManager and target is PlayerManager`）只 `target.take_damage(final_dmg)`，无 `show_damage_number`。
- 对称实体对照：`scripts/ui/enemy_ui.gd:183-186` `_animate_damage`（modulate 闪红 `Color(1.5,0.3,0.3)` 0.05s → 恢复 0.15s）；玩家区域 `scenes/BattleScene.tscn:86` `PlayerArea` 是纯 `Control` 节点无脚本，无任何受击 modulate 动画。
- 修复路径：在 `_connect_signals()` 加 `player_manager.player_damaged.connect(_on_player_damaged)`，回调内统一驱动 `player_area` 闪红 tween + `show_damage_number`，复用 `ImpactConfig` 分档参数。