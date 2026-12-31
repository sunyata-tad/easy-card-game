---
id: 2026-10-06-godot-battle-script-init-and-play-card-flow
title: Godot 卡牌游戏从脚本初始化可玩战斗并出牌的完整流程
category: coding-pattern
nature: methodology
created_at: 2026-10-06T21:44:34
updated_at: 2026-10-06T21:44:34
tags: [godot, card-game, battle-init, script-driven, autoload]
keywords: [godot, battle-controller, game-data, initialize-new-run, start-battle, play-card, get-hand, end-player-turn, autoload, card-system]
problem_patterns: [script-driven-battle-init, playable-battle-without-ui, card-play-from-script]
source_sessions: [ses_eee93a4d0ffev6KRbmxTEnWN0W]
project: card
severity: medium
quality_score: 86
hit_count: 12
last_hit_at: 2026-11-05T00:59:12
low_quality_hit_count: 0
tier: S
related_experiences: [2026-10-06-godot-battle-init-deck-source-constraint]
---

# Godot 卡牌游戏从脚本初始化可玩战斗并出牌的完整流程

## Scenario

在 Godot 卡牌游戏（类杀戮尖塔架构）中，需要从脚本（非 UI 交互）初始化一个**可玩战斗**：有手牌、能出牌、能结束回合。典型场景包括：自动化测试、SceneTree 脚本驱动验证、AI bot 演示、调试快速进入战斗。

核心难点：战斗场景的牌组**不通过场景切换 data 参数传递**，而是强制从全局 GameData autoload 读取。若未先初始化 GameData，战斗中无手牌可出。

## Key Signals

- 战斗开始后 `card_system.get_hand()` 返回空数组 → GameData 未初始化牌组
- `battle_controller.play_card(card, null)` 对 `single_enemy` 类型卡牌返回 false 并设置 `pending_card` → 缺少目标参数
- `end_player_turn()` 在非玩家回合调用无效（静默返回）→ 状态机不在玩家回合
- 直接构造 `BattleController.new()` 后调用 `setup_battle` 报 UI 节点查找错误 → 缺少有效 Control 根节点

## Essence

战斗初始化的**必要前置条件**是 `GameData.initialize_new_run()`，它从 `data/decks.json` 加载 starter_deck 到 `player_deck`。战斗场景 `battle.gd` 在 `_initialize_battle` 中强制调用 `GameData.get_deck()` 取牌组，忽略 `data` 参数中的牌组字段。

出牌的**核心约束**是 `single_enemy` 类型卡牌必须传 `target`（EnemyUnit 实例），否则 `play_card` 返回 false 并进入 pending 状态等待 UI 选目标；`self` 类型卡牌可不传 target（内部自动填 player_manager）。

首回合抽牌由状态机自动完成（DRAW_PHASE），无需手动 `draw_cards`。

## Approach

### 方式 A：走场景切换（推荐，UI 完整）

```gdscript
# 1. 初始化 GameData 牌组（最简，不经过 UI）
GameData.initialize_new_run()
GameData.player_strength = 5
GameData.player_dexterity = 5

# 2. 准备敌人并进入战斗场景
var enemy = GameData.enemy_database.get_enemy("test_dummy")
GameManager.start_battle([enemy], true)  # test_mode=true 显示秒杀按钮
```

战斗场景加载后，`battle.gd` 自动 `setup_battle` + `start_battle`，首回合自动抽牌。

### 方式 B：直接构造 BattleController（需 UI 节点）

```gdscript
GameData.initialize_new_run()
var bc = BattleController.new()
bc.setup_battle(some_control_node, GameData.get_deck(), [enemy])
bc.start_battle()
```

注意：`setup_battle` 第一个参数是 `root_node: Control`，UIController 会在此节点下查找手牌区/敌人区等子节点，传空或错误节点会导致 UI 操作报错。

### 出牌脚本调用模板（获取手牌→选目标→出牌）

```gdscript
# 前提：battle_controller 已 setup_battle + start_battle，且处于玩家回合
var hand: Array = battle_controller.card_system.get_hand()
if hand.is_empty():
    return
var card: CardData = hand[0]
var target = null
if card.target_type == "single_enemy":
    var alive = battle_controller.enemy_system.get_alive_enemies()
    if alive.is_empty():
        return
    target = alive[0]
# self 类型卡牌可不传 target（play_card 内部会自动填 player_manager）
battle_controller.play_card(card, target)        # 无动画
# battle_controller.play_card_with_animation(card, target, card_node)  # 带动画
```

### 结束回合脚本调用

```gdscript
battle_controller.end_player_turn()
```

## Faster Next Time

- **先初始化 GameData 再进战斗**：任何脚本驱动的战斗测试，第一步永远是 `GameData.initialize_new_run()`，否则牌组为空。
- **检查卡牌 target_type 决定是否传 target**：`single_enemy` 必须传，`self` 可省略，避免 pending 状态。
- **用 test_mode=true 获得秒杀按钮**：`GameManager.start_battle(enemies, true)` 会显示秒杀敌人按钮，便于测试快速推进。
- **首回合无需手动抽牌**：`start_battle()` 后状态机自动进入 DRAW_PHASE 抽 `rules.initial_draw_count` 张。
- **优先用方式 A**：方式 B 需要 UI 节点树，仅测试纯逻辑时才考虑。

## Applicability Boundaries

- **适用**：Godot 4.x 卡牌游戏、使用 autoload GameData + BattleController 架构、类杀戮尖塔的牌组/手牌/弃牌堆模型。
- **不适用**：非 Godot 引擎、不使用 autoload 全局单例的架构、牌组直接通过场景 data 传递的设计。
- **方式 B 限制**：`setup_battle` 依赖 UI 节点树查找手牌区/敌人区子节点，无 UI 场景会报错。

## Evidence or Examples

项目本地证据（card 项目，2026-10-06 探索）：

- autoload 注册：`project.godot:20-27`（GameManager/GameData/SaveManager/CardPoolManager 等）
- `GameData.initialize_new_run()`：`scripts/game_data.gd:42-62`，调用 `card_database.load_starter_deck()` 填充 `player_deck`，重置血量/属性/遗物/金币
- `GameData.get_deck()`：`scripts/game_data.gd:82-83`，返回 `player_deck.duplicate()`
- 牌组来源：`scripts/card_database.gd:66-73` `load_starter_deck()` 从 `res://data/decks.json` 读取，已确认文件存在且非空（10 张牌：裂击×3、破绽×2、压制×2、铁壁×3）
- 进战斗入口：`scripts/game_manager.gd:128-131` `start_battle(enemies, test_mode)` → `change_scene(GameScene.BATTLE, data)`
- 战斗场景初始化：`scripts/battle.gd:78-109` `receive_data`/`_initialize_battle`，强制 `deck_data = GameData.get_deck()`（不从 data 传）
- `BattleController.setup_battle()`：`scripts/battle/battle_controller.gd:67-85`
- `BattleController.start_battle()`：`scripts/battle/battle_controller.gd:95-99`，启动状态机进入 DRAW_PHASE
- `BattleController.play_card(card, target)`：`scripts/battle/battle_controller.gd:441-465`，出牌核心（无动画）
- `BattleController.play_card_with_animation(card, target, card_node)`：`scripts/battle/battle_controller.gd:583-606`，带动画出牌
- `BattleController.end_player_turn()`：`scripts/battle/battle_controller.gd:467-471`
- `CardSystem.get_hand()`：`scripts/systems/card_system.gd:192-193`，返回 `hand.duplicate()`
- 测试敌人：`data/enemies/test_dummy.json` 存在，可通过 `GameData.enemy_database.get_enemy("test_dummy")` 获取