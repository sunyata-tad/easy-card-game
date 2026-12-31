---
id: 2026-11-02-enemy-ai-target-selection-strategy-gap
title: AI 策略标签只覆盖部分决策维度时目标选择退化为纯随机
category: architecture
nature: pitfall
created_at: 2026-11-02T17:54:57
updated_at: 2026-11-02T17:58:23
tags: [敌人AI, 目标选择, 策略标签, 随机退化, 意图博弈]
keywords: [enemy_ai, pick_target, ai_type, randi, target_dice, 对拼, 拦截, 意图连线, 策略维度, 受击体]
problem_patterns: [策略标签未覆盖全部决策维度, 读意图型博弈AI目标纯随机, 命名暗示与实现不符]
source_sessions: [ses_e64679e9fffeDN34ZYl42qH053]
project: card
severity: medium
quality_score: 82
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-22-battle-system-redesign-small-deck-energy-speed, 2026-10-30-enemy-config-to-runtime-transfer-chain]
---

# AI 策略标签只覆盖部分决策维度时目标选择退化为纯随机

## Scenario

回合制对抗游戏中，敌人 AI 需要在每个槽位做出两个决策：**选哪张牌** + **选哪个目标**。代码中存在一个策略标签（如 `ai_type = aggressive/defensive/balanced`），命名暗示不同策略下敌人行为有整体差异。玩家核心乐趣来自"读敌人意图做反制博弈"——观察敌人指向后决定自己如何出牌。

当只调查"敌人目标选择是否有策略"时，发现目标选择是 `randi()` 纯随机，策略标签完全没有进入目标选择路径。这是一个容易被忽视的架构缺口：策略标签只覆盖了"选牌"维度，"选目标"维度被遗忘。

## Key Signals

出现以下任一信号，说明 AI 策略标签未覆盖全部决策维度：

1. **策略标签只在选牌函数里被 match/分支，选目标函数里找不到它的引用**——grep `ai_type` 只命中 `_pick_best_card`，`_pick_target` 里无任何分支。
2. **选目标函数体只有一行随机**：`return randi() % count`，没有任何条件判断、打分、排序。
3. **玩家反馈"对拼全靠运气""读不出意图""敌人指向空位"**——纯随机目标会指向空槽、多敌人撞同一目标、无法形成可预判的威胁。
4. **目标实体的"个体性"被丢弃**：选目标函数返回的 `target` 永远是整体对象（如 `player_manager`），具体槽位信息只放在辅助字段（如 `target_dice`）里供 UI/匹配用，不参与伤害结算。

## Essence

核心张力是**"策略"命名承诺 vs 实现覆盖范围**的错位：

- 策略标签（aggressive/defensive/balanced）在语义上承诺"敌人整体行为风格不同"。
- 实现上只作用于"选牌"一个决策维度，"选目标"维度退化为均匀随机。
- 结果是三种策略在目标选择上**行为完全一致**，命名构成误导。

对"读意图型博弈"游戏而言，这不仅是命名问题，而是**核心机制失效**：玩家无法从敌人意图中提取可反制的信息，对拼/拦截变成运气事件，博弈深度坍塌为选牌层面的浅层策略。

## Approach

### 审查：确认策略标签是否覆盖全部决策维度

1. 定位 AI 决策入口（如 `decide_plays`），列出它调用的所有子决策函数（选牌、选目标、选槽位……）。
2. 对每个子决策函数 grep 策略标签变量名，确认是否被读取并影响输出。
3. 若某子决策函数体内只有随机/固定逻辑而无策略分支，标记为"策略未覆盖维度"。
4. 确认目标实体的粒度：返回的 `target` 是整体对象还是独立受击体？辅助字段（如 `target_dice`）是否参与伤害结算还是仅用于 UI/匹配？

### 设计：补全目标选择策略时须先对齐的决策维度

在动手改 `_pick_target` 前，必须先回答以下问题，因为它们决定改动范围是"只改一个函数"还是"动整个受击模型"：

1. **目标粒度**：槽位是独立受击体（各自 HP）还是整体受击体的匹配键？若保持整体 HP，选目标只影响"是否对拼/拦截"不影响伤害去向。
2. **策略输入信号**：目标选择可基于的信息——目标槽是否已装牌、装牌伤害值/类型、目标速度、自己卡牌伤害、速度差（拦截可行性）。
3. **策略与选牌的关系**：复用现有 `ai_type` 扩展到选目标（aggressive 主动找高威胁对拼、defensive 避开高伤找空槽），还是引入正交的新维度（如 `targeting_type`）。
4. **随机性保留程度**：完全确定性会让读意图太容易失去紧张感；完全随机无博弈；折中方案是"策略定候选集 → 集内随机"或"打分 + softmax 采样"。

### 备选方案对比

| 方案 | 改动范围 | 博弈保留 | 实现复杂度 |
|------|----------|----------|-----------|
| 保持纯随机 | 无 | 无（现状） | 最低 |
| 策略定候选集 + 集内随机 | 仅 `_pick_target` | 有，且保留紧张感 | 低 |
| 打分 + softmax 采样 | 仅 `_pick_target` + 调参 | 有，可调难度 | 中 |
| 槽位独立受击体 + 策略选目标 | 整个受击模型 + UI + 结算 | 最高，但量级改动 | 高 |

推荐先采用"策略定候选集 + 集内随机"：改动局部、保留博弈紧张感、不触碰受击模型。待确认目标粒度需求后再考虑是否升级到独立受击体。

## Faster Next Time

- 审查 AI 时，**同时 grep 策略标签在所有子决策函数中的出现**，而非只看选牌函数。一条命令即可暴露覆盖缺口。
- 看到 `randi() % count` 作为唯一目标选择逻辑时，立即标记为"策略未覆盖维度"，不必再深挖。
- 调查"是否有策略"时，先确认 `target` 返回的是整体还是个体——这决定了"选目标"是否有实际机制意义还是仅 UI 匹配键。
- 设计敌人 AI 策略时，把"决策维度清单"（选牌/选目标/选槽位/选时机）显式列出，逐维度确认策略标签是否覆盖，避免维度被遗忘。

## Applicability Boundaries

- **适用**：回合制对抗游戏、敌人有显式 AI 决策代码、存在策略标签/难度分级、核心乐趣包含"读意图反制"。
- **不适用**：纯随机敌人是设计意图的游戏（如某些 Roguelike 故意让敌人无脑随机）；实时动作游戏（目标选择由空间/寻路决定，不在本模式范畴）；无策略标签的简单 AI（不存在命名误导问题）。
- **重新评估触发条件**：当游戏引入"槽位独立受击体"机制时，目标选择获得独立机制意义，须重新设计策略；当新增 AI 策略标签时，须检查它是否覆盖全部决策维度。

## Evidence or Examples

本项目（card，Godot/GDScript 卡牌游戏）的调查证据：

- 决策入口：`scripts/battle/enemy_ai.gd:7` `decide_plays()` 逐槽位调用 `_pick_best_card` + `_pick_target`。
- 选目标逻辑 `enemy_ai.gd:105-113` `_pick_target`：
  - `card.target_type == "single_enemy"` 分支内：`var dice_slot = randi() % player_slots`——纯随机，无任何策略输入。
  - 返回 `{"target": player_manager, "target_dice": {"is_player": true, "slot_index": dice_slot}}`——`target` 永远是玩家整体，`target_dice` 仅作 UI/匹配键。
- 策略标签 `ai_type` 仅在 `_pick_best_card`（`enemy_ai.gd:28-44`）的 match 分支中使用，`_pick_target` 内无引用。
- `target_dice` 实际消费方：
  - UI 连线：`ui_controller.gd:2117` `show_enemy_intent()` 画敌人→玩家骰子红色箭头；双向连线时合并为 `ClashArrow`（`ui_controller.gd:837-852`）。
  - 对拼检测：`battle_controller.gd:735` `_is_clash_pair`——双方互指则同时结算、伤害抵消。
  - 单向拦截：`battle_controller.gd:853` 附近——高速方指低速方则强制对拼。
- 现状问题：可能指向玩家空骰子槽（无威胁信息）；多敌人可能随机撞同一颗玩家骰子（威胁退化）；对拼是否发生全靠 `randi()`，玩家无法用读意图做反制博弈。