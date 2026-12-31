---
id: 2026-10-06-godot-battle-init-deck-source-constraint
title: Godot 战斗场景牌组来源约束与出牌目标参数陷阱
category: coding-pattern
nature: pitfall
created_at: 2026-10-06T21:44:34
updated_at: 2026-10-06T21:44:34
tags: [godot, battle-init, deck-source, card-target, pitfall]
keywords: [godot, battle-gd, get-deck, initialize-new-run, play-card, single-enemy, target-type, pending-card, deck-empty, data-parameter-ignored]
problem_patterns: [deck-not-passed-through-scene-data, card-target-required-but-missing, battle-init-without-gamedata]
source_sessions: [ses_eee93a4d0ffev6KRbmxTEnWN0W]
project: card
severity: medium
quality_score: 84
hit_count: 11
last_hit_at: 2026-11-05T00:59:12
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-06-godot-battle-script-init-and-play-card-flow]
---

# Godot 战斗场景牌组来源约束与出牌目标参数陷阱

## Scenario

在 Godot 卡牌游戏中通过脚本进入战斗时，容易踩两个坑：(1) 以为可以通过 `GameManager.start_battle` 的 data 参数传牌组，实际被忽略；(2) 对 `single_enemy` 类型卡牌调用 `play_card` 不传 target，导致返回 false 且卡牌进入 pending 状态。

## Key Signals

- **陷阱 1 信号**：战斗开始后手牌为空，`card_system.get_hand()` 返回 `[]`，但 `data` 参数中明明传了牌组。
- **陷阱 2 信号**：`play_card(card, null)` 返回 false，`battle_controller.pending_card` 被设置为该卡牌，状态机进入等待 UI 选目标状态。
- **根因 1**：`battle.gd` 的 `_initialize_battle` 中 `deck_data = GameData.get_deck()`，完全忽略 `data` 中的牌组字段。
- **根因 2**：`play_card` 对 `card.target_type == "single_enemy"` 且 `target == null` 的分支，设置 `pending_card = card` 并 return false。

## Essence

**陷阱 1（牌组来源约束）**：战斗场景的牌组来源是**全局 GameData autoload**，不是场景切换 data 参数。这是反直觉的，因为 `start_battle(enemies, test_mode)` 的 data 看似是通用数据通道，但牌组字段被 `_initialize_battle` 硬编码为 `GameData.get_deck()`。设计意图：保证战斗牌组与玩家 run 状态一致，防止外部传入不一致牌组。

**陷阱 2（出牌目标参数）**：`play_card(card, target)` 的 target 参数语义按 `card.target_type` 分流：
- `"self"`：可不传，内部自动填 `player_manager`
- `"single_enemy"`：**必须传** EnemyUnit 实例，否则进入 pending 状态
- 其他：按卡牌逻辑处理

pending 机制是为 UI 拖拽设计的（玩家拖牌到敌人），脚本调用应主动传 target 避免 pending。

## Approach

### 正确：初始化 GameData 后进战斗

```gdscript
# 正确：先初始化 GameData，战斗场景会自动取牌组
GameData.initialize_new_run()
var enemy = GameData.enemy_database.get_enemy("test_dummy")
GameManager.start_battle([enemy], true)
```

### 错误：试图通过 data 传牌组（被忽略）

```gdscript
# 错误：data 中的 deck 字段会被 battle.gd 忽略
var custom_deck = [card1, card2]
# start_battle 签名不接受 deck，无法绕过
GameManager.start_battle([enemy], true)  # 牌组仍来自 GameData
```

### 正确：single_enemy 卡牌必须传 target

```gdscript
var hand = battle_controller.card_system.get_hand()
var card = hand[0]
if card.target_type == "single_enemy":
    var target = battle_controller.enemy_system.get_alive_enemies()[0]
    battle_controller.play_card(card, target)   # 正确
else:
    battle_controller.play_card(card, null)      # self 类型可以
```

### 错误：single_enemy 不传 target

```gdscript
# 错误：返回 false，pending_card 被设置，等待 UI 选目标
battle_controller.play_card(single_enemy_card, null)
```

## Faster Next Time

- **进战斗前永远先 `GameData.initialize_new_run()`**：这是脚本驱动战斗的硬前置，无需检查 data 参数是否支持牌组。
- **出牌前检查 `card.target_type`**：`single_enemy` 必须传 target，`self` 可省略，写一个 helper 函数封装此判断。
- **检测 pending 状态**：若 `play_card` 返回 false 且 `battle_controller.pending_card != null`，说明 target 缺失，应立即补传 target 或清除 pending。
- **代码审查检查点**：任何调用 `start_battle` 的代码，确认前面有 `initialize_new_run`；任何调用 `play_card` 的代码，确认 target 参数与 card.target_type 匹配。

## Applicability Boundaries

- **适用**：Godot 卡牌游戏、battle.gd 硬编码从 GameData 取牌组的架构、BattleController.play_card 按 target_type 分流的设计。
- **不适用**：牌组通过场景 data 传递的架构、不使用 pending 机制的出牌接口。
- **陷阱 1 是实现细节**：若未来 battle.gd 改为从 data 取牌组，此约束失效，需重新验证。

## Evidence or Examples

项目本地证据（card 项目，2026-10-06 探索）：

- **陷阱 1 代码位置**：`scripts/battle.gd:84` `_initialize_battle(data)` 中 `deck_data = GameData.get_deck()`（行 98 附近），`data` 仅支持 `enemies` 和 `test_mode` 字段
- **陷阱 2 代码位置**：`scripts/battle/battle_controller.gd:441-465` `play_card` 方法，关键分支：
  ```gdscript
  if card.target_type == "self": target_to_use = player_manager
  elif card.target_type == "single_enemy" and target == null:
      pending_card = card; return false
  ```
- `start_battle` 签名：`scripts/game_manager.gd:128` `func start_battle(enemies: Array = [], test_mode: bool = false)`，无 deck 参数
- 敌人为空时的兜底：`battle_controller.gd:82-85` 使用 `test_dummy`，`data/enemies/test_dummy.json` 已确认存在