---
id: 2026-10-30-battle-ui-multi-character-landing-audit
title: 战斗 UI 多角色布局落地状态审计与不对称中间状态识别
category: architecture
nature: methodology
created_at: 2026-10-30T15:34:56
updated_at: 2026-10-30T15:34:56
tags: [battle-ui, multi-character, landing-audit, asymmetric-state, slot, architecture-evolution, turn-based]
keywords: 战斗UI, 多角色, 落地状态审计, 不对称中间状态, 角色槽位化, PlayerSlot, EnemySlot, update_enemy_display, _create_enemy_node, update_player_display, _create_player_slot, VBoxContainer, 静态单角色, 动态多实例, 改造模板
problem_patterns: 架构经验部分落地未完成, 玩家侧静态单角色与敌人侧动态多实例不对称, 槽位化设计未实现, multi-character-slot-not-implemented, asymmetric-player-enemy-architecture
source_sessions: [ses_e792fbf23ffeKfOtHQLCtuqOBF]
project: card
severity: low
quality_score: 72
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-28-battle-ui-left-right-layout-multi-character-slot
---

# 战斗 UI 多角色布局落地状态审计与不对称中间状态识别

## Scenario

当团队已制定了一套战斗 UI 架构改造方案（如"左右对峙 + 角色槽位化 + 资源指示器随角色"），并在部分 commit 中落地了场景结构改造（如 PlayerArea/EnemyArea 改为 VBoxContainer），但尚未完成全部改造（如角色槽位化、动态创建方法）。此时需要规划下一步改造，必须先确认：

1. 已有架构经验的哪些部分已落地、哪些未落地？
2. 当前代码的实际状态是什么（精确的尺寸、布局参数、已实现/未实现的方法）？
3. 是否存在"一侧已多实例化、另一侧仍静态单角色"的不对称中间状态？

典型触发条件：准备缩小角色 slot 尺寸以支持多角色并排，需要先摸清当前布局基线和已实现/未实现的边界。

## Key Signals

出现以下信号说明需要做架构经验落地状态审计：

1. 已有架构经验描述了完整设计方案，但不确定哪些已落地。
2. 准备基于已有经验继续改造，但需要确认起点状态。
3. 经验描述的节点类型（如"PlayerArea: Control → VBoxContainer"）与当前代码可能已不一致（经验记录的是改造前/改造后的状态，当前可能是中间状态）。
4. 一侧（如敌人）已有动态创建方法（`update_xxx_display` + `_create_xxx_node`），另一侧（如玩家）只有静态更新方法（`update_xxx_display` 仅更新文本，不创建节点）。
5. 查找预期文件（如 `player_slot.gd`）未找到，说明槽位化尚未实现。

## Essence

架构改造通常是渐进式的，会产生**不对称中间状态**：场景结构改造（容器类型变更）往往先落地，而组件化/槽位化（新建 Slot 脚本 + 动态创建方法）后落地。这种不对称表现为：

- **容器层已改造**：PlayerArea/EnemyArea 已从 Control/HBox 改为 VBoxContainer（场景结构对称）。
- **组件层未改造**：一侧（敌人）已实现动态多实例（`_create_enemy_node` 实例化 `EnemyUI.tscn`），另一侧（玩家）仍是场景静态节点（PlayerSprite/HPBar/EnergyDots 写死在 .tscn 中，无 `_create_player_slot`）。

审计的核心方法是：**逐层对比"经验描述的目标态"与"代码实际态"**，按"场景结构 / 组件脚本 / 动态创建方法 / 布局参数"四个维度分别确认落地状态，识别差距。

## Approach

### 1. 四维度落地状态审计

对每条已有架构经验，按以下四个维度审计：

| 维度 | 审计方法 | 判定 |
|------|----------|------|
| 场景结构 | 读取 .tscn，检查节点类型是否与经验目标态一致 | PlayerArea/EnemyArea 是否为 VBoxContainer |
| 组件脚本 | glob 查找预期新建的脚本文件 | player_slot.gd / PlayerSlot.tscn 是否存在 |
| 动态创建方法 | grep 查找经验中描述的方法名 | _create_player_slot / _create_enemy_slot 是否存在 |
| 布局参数 | 读取 .tscn 中 offset/custom_minimum_size/separation | 记录当前基线值 |

### 2. 识别不对称中间状态

对比两侧（玩家/敌人）的实现模式：

- **已实现侧（模板）**：定位 `update_xxx_display`（遍历数组 + 清理重建）和 `_create_xxx_node`（实例化场景 + setup + connect 信号 + 设置 size_flags）。
- **未实现侧（待改造）**：确认其 `update_xxx_display` 是否仅更新文本而不创建节点；确认其角色节点是否为 .tscn 静态节点。

### 3. 以已实现侧为模板规划改造

将已实现侧的代码模式直接迁移到未实现侧：

- 新建 `PlayerSlot.tscn` + `player_slot.gd`（类比 `EnemyUI.tscn` + `enemy_ui.gd`）。
- 新建 `_create_player_slot`（类比 `_create_enemy_node`：实例化 + setup + connect + size_flags）。
- 改造 `update_player_display` 为遍历多角色创建 slot（类比 `update_enemy_display` 的清理重建模式）。
- 调整容器 separation 和区域宽度以容纳多角色并排。

### 4. 记录当前布局参数基线

审计时同步记录当前精确的尺寸/偏移/行号，作为改造前基线，避免改造后无法回溯对比。

## Faster Next Time

- **改造前先做四维度落地审计**：不要假设已有经验已全部落地，逐维度确认"场景结构 / 组件脚本 / 动态创建方法 / 布局参数"的实际状态。
- **识别不对称中间状态**：若一侧已有 `_create_xxx_node` 而另一侧没有，说明改造进行了一半，未实现侧应直接复用已实现侧的代码模式。
- **以已实现侧为模板**：不要从零设计未实现侧的槽位化，直接参照已实现侧的 `update_xxx_display` + `_create_xxx_node` 模式迁移。
- **记录改造前基线**：审计时记录当前布局参数（尺寸/偏移/separation/行号），改造后可对比验证。
- **经验描述可能是中间状态**：已有经验中"X → Y"的描述可能记录的是改造过程，当前代码可能已处于 Y 状态，需实际读取确认而非假设。

## Applicability Boundaries

**适用**：

- 已有架构经验描述了完整改造方案，需要确认落地状态并规划下一步。
- 渐进式改造产生了不对称中间状态（一侧已改造、另一侧未改造）。
- 准备基于已有经验继续改造，需要摸清当前基线。

**不适用**：

- 全新项目无已有架构经验可参考（直接设计即可，无需审计）。
- 改造已全部落地（无需审计差距）。
- 非渐进式改造（一次性全量重构，不存在中间状态）。

**重新评估条件**：

- 若审计发现已有经验与实际代码完全偏离（非部分落地而是方案被推翻）→ 应触发经验修正而非继续基于旧经验改造。
- 若不对称中间状态长期存在且无改造计划 → 可能说明已实现侧的模式不适用于另一侧，需重新评估。

## Evidence or Examples

- 项目 `card`（Godot 4 卡牌战斗游戏）多角色布局落地状态审计（2026-10-30）：
  - **场景结构（已落地）**：`BattleScene.tscn` 中 `PlayerArea`（第 67 行）和 `EnemyArea`（第 53 行）均已为 `VBoxContainer`，与经验 `2026-10-28-battle-ui-left-right-layout-multi-character-slot` 的目标态一致。
  - **组件脚本（未落地）**：`player_slot.gd` / `PlayerSlot.tscn` 不存在；玩家侧无独立 Slot 组件，PlayerSprite(80×64)/HPBar(80×10)/EnergyDots(80×12) 均为 `BattleScene.tscn` 静态节点。
  - **动态创建方法（不对称）**：敌人侧已实现 `update_enemy_display`（ui_controller.gd 第 436 行，遍历 enemies 清理重建）+ `_create_enemy_node`（第 461 行，实例化 `EnemyUI.tscn`）；玩家侧 `update_player_display`（第 508 行）仅更新 HPLabel/HPBar/BlockLabel 文本，无 `_create_player_slot`。
  - **布局参数基线**：PlayerArea 宽 120px（offset 10→130）separation=3；EnemyArea 宽约 130px（offset -140→-10）separation=16；EnemyUI.tscn 根节点 custom_minimum_size=Vector2(120,165)，EnemySprite offset 8,4→112,72（104×68）。
  - **结论**：已有经验的"场景结构改造"已落地，"角色槽位化"未落地；敌人侧多实例模式可作为玩家侧改造模板。