---
id: 2026-10-22-card-battle-core-rules-no-energy-yugioh-draw
title: 卡牌战斗系统核心规则架构：无能量系统 + 游戏王式抽牌 + 状态机回合
category: architecture
nature: decision
created_at: 2026-10-22T17:30:04
updated_at: 2026-10-22T17:30:04
tags: [card-battle, no-energy-system, yugioh-draw, state-machine, pile-management]
keywords: [battle-rules, draw-per-turn, hand-size-limit, energy-system, turn-flow, state-machine, draw-pile, discard-pile, exhaust-pile, multi-enemy, play-condition, pay-life]
problem_patterns: [understanding-battle-system-architecture, locating-battle-rule-parameters, modifying-battle-core-rules]
source_sessions: [ses_eaf62da4bffemcOO6zbHn1y6mu]
project: card
severity: medium
quality_score: 79
hit_count: 2
last_hit_at: 2026-10-29T17:40:53
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-16-effect-system-three-layer-hook-chain-architecture, 2026-10-16-card-tag-behavior-system-retain-innate-exhaust, 2026-10-06-godot-battle-script-init-and-play-card-flow]
---

# 卡牌战斗系统核心规则架构：无能量系统 + 游戏王式抽牌 + 状态机回合

## Scenario

需要理解或修改一个类杀戮尖塔卡牌战斗项目的核心规则机制时，会面临以下问题：每回合抽几张牌、手牌上限、能量/费用系统如何工作、回合流程、牌堆管理方式。该项目的战斗系统由 7 个核心模块协作（BattleController / TurnManager / CardSystem / PlayerManager / EnemySystem / StateMachine / BattleRules），规则参数集中在 BattleRules 中，但实际行为分散在各模块，不掌握整体架构容易改错位置或遗漏联动。

## Key Signals

- 搜索 `energy / mana / cost` 在 `scripts/` 下无匹配 → 该项目无传统能量系统
- `BattleRules` 中有 `initial_draw_count=5`、`turn_draw_count=1` → 游戏王式抽牌（首回合 5 张，后续每回合 1 张）
- `CardSystem` 有四个牌堆：`draw_pile / hand / discard_pile / exhaust_pile`
- `StateMachine` 用 enum 定义 8 个战斗状态 + 合法转换表
- `EnemySystem.enemies` 是 Array → 支持多敌人
- `PlayerManager` 无 energy 字段，但有 `pay_life()` 方法 → 生命即资源

## Essence

该战斗系统的核心架构决策有三处非显而易见的设计选择，偏离了主流杀戮尖塔类游戏：

1. **无传统能量/费用系统**：出牌不消耗能量。替代机制是 `play_condition`（出牌条件，如"HP 低于 10% 才可打出"）和 `pay_life()`（直接扣 HP 作为代价）。力量（strength）影响攻击力、敏捷（dexterity）影响格挡值，但都不是出牌门槛。

2. **游戏王式抽牌而非杀戮尖塔式**：每回合固定抽 1 张（非 3 张），且**允许超过手牌上限**（可抽到 11 张），回合结束时通过弃牌阶段降回上限。带 `Retain` 标签的牌不计入弃牌数量。

3. **抽牌堆空时不自动洗回弃牌堆**：`draw_cards()` 抽空时只 emit `deck_exhausted` 信号并 break，不自动重洗。需卡牌效果显式调用 `manual_shuffle_discard_to_draw()` 才会洗回。遗物"终末轮回"觉醒态下，牌库为空时抽卡即判失败。

回合流程由状态机驱动：`INIT → DRAW_PHASE → PLAYER_TURN ⇄ RESOLVING → ENEMY_TURN → TURN_END → (循环回 DRAW_PHASE)`，终态为 `VICTORY / DEFEAT`。回合数只在玩家回合开始时 +1（玩家+敌人一对只算 1 个完整回合）。

## Approach

1. **定位规则参数**：所有可配置战斗参数集中在 `scripts/systems/battle_rules.gd`，包括 `initial_draw_count`、`turn_draw_count`、`max_hand_size`、`initial_max_hp`、`discard_attack_per_turn`、`discard_to_max_at_end`。修改这些字段即可实时生效，无需改其他模块。
2. **定位回合流程逻辑**：`scripts/battle/state_machine.gd` 定义状态和合法转换表；`scripts/battle/battle_controller.gd` 的 `_on_draw_phase()` / `_on_player_turn_phase()` / `_on_enemy_turn_phase()` / `_on_turn_end_phase()` 是各阶段入口。
3. **定位牌堆操作**：`scripts/systems/card_system.gd` 管理四堆，关键方法：`draw_cards()` / `play_card()` / `discard_specific_card()` / `exhaust_card()` / `manual_shuffle_discard_to_draw()`。
4. **定位玩家/敌人状态**：`scripts/systems/player_manager.gd`（HP、block、strength、dexterity、buff、relic）；`scripts/systems/enemy_system.gd` + `enemy_unit.gd`（多敌人，各自独立 HookChain + BuffManager + intent）。
5. **从 JSON 覆盖规则**：`BattleRules.from_json(path)` 可加载战斗特殊规则覆盖默认值，格式 `{"initial_draw_count": 3, "max_hand_size": 8}`。
6. **理解扩展机制**：伤害计算、死亡判定、战斗结束等关键逻辑通过 `HookChain` 支持扩展；遗物通过 `RelicManager` + 钩子链实现规则动态修改。

## Faster Next Time

- 修改战斗规则数值时，**先查 `battle_rules.gd`**，不要在 BattleController / CardSystem / PlayerManager 中找硬编码——它们已被集中到 BattleRules。
- 判断"是否有能量系统"时，直接查 `PlayerManager` 和 `CardData` 的字段列表，无 `energy/mana/cost` 即确认无能量系统，不要反复搜索。
- 理解回合流程时，先看 `state_machine.gd` 的 `_valid_transitions` 字典，它完整定义了合法状态跳转，比追代码调用链更快。
- 牌堆相关需求先查 `card_system.gd` 的方法签名，四堆操作（抽/打/弃/消耗/洗回/墓地回手/回牌库）均已实现，避免重复造轮子。

## Applicability Boundaries

- **适用**：该项目（card）的战斗系统修改、扩展、调试；理解类杀戮尖塔但融合游戏王抽牌机制的卡牌战斗设计。
- **不适用**：有传统能量/法力系统的卡牌战斗项目；纯杀戮尖塔式抽牌（每回合 3 张 + 能量恢复）的项目；非 Godot/GDScript 项目。
- **重新评估条件**：若项目引入能量系统（新增 `energy/mana` 字段），或改为杀戮尖塔式抽牌（`turn_draw_count` 改为 3），或牌堆改为自动洗回机制，本经验的第 1-3 条核心决策需重新审视。

## Evidence or Examples

**规则参数定义**（`scripts/systems/battle_rules.gd`）：
```gdscript
var initial_draw_count: int = 5      # 战斗开始时抽牌数
var turn_draw_count: int = 1         # 每回合抽牌数（游戏王模式）
var max_hand_size: int = 10          # 手牌上限
var initial_max_hp: int = 80         # 初始血量
var discard_attack_per_turn: int = 1 # 弃牌攻击每回合次数
var discard_to_max_at_end: bool = true # 回合结束弃牌到手牌上限
```

**抽牌逻辑**（`scripts/battle/battle_controller.gd` 第 151 行）：
```gdscript
var draw_count = rules.initial_draw_count if is_first_turn else rules.turn_draw_count
```
注释（第 167-168 行）："每回合开始必定抽 1 张（游戏王模式），即使手牌已达上限也会抽到 11 张；超出的部分由回合结束的弃牌阶段处理"

**四堆定义**（`scripts/systems/card_system.gd` 第 13-16 行）：
```gdscript
var draw_pile: Array = []     # 抽牌堆（牌库）
var hand: Array = []          # 手牌
var discard_pile: Array = []  # 弃牌堆
var exhaust_pile: Array = []  # 消耗堆（本场不再使用）
```

**状态机合法转换**（`scripts/battle/state_machine.gd` 第 38-47 行）：
```
INIT → DRAW_PHASE → PLAYER_TURN ⇄ RESOLVING → ENEMY_TURN → TURN_END → DRAW_PHASE(循环)
                                                              ↓
                                                        VICTORY / DEFEAT (终态)
```

**无能量系统的替代机制**：
- `CardData.play_condition`（`scripts/card_data.gd` 第 17 行）：出牌条件，如 `{"type": "hp_below_percent", "value": 10}`
- `PlayerManager.pay_life()`（`scripts/systems/player_manager.gd` 第 125-139 行）：直接扣 HP 作为代价

**抽空不自动洗回**（`scripts/systems/card_system.gd` 第 58-60 行）：抽空时只 `emit deck_exhausted` 信号并 break；手动洗回需调 `manual_shuffle_discard_to_draw()`（第 325-332 行），仅在 `effect_resolver.gd` 第 309 行的卡牌效果中调用。

**多敌人支持**（`scripts/systems/enemy_system.gd` 第 8 行）：`var enemies: Array = []`；每个 `EnemyUnit` 拥有独立 `HookChain` + `BuffManager` + `current_intent`；敌人回合按顺序执行（`battle_controller.gd` 第 282-287 行）。