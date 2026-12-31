---
id: 2026-10-30-enemy-deck-cardsystem-hosted-per-turn-rebuild
title: 敌人牌库 CardSystem 托管架构与手牌交互边界
category: architecture
nature: decision
created_at: 2026-10-30T13:07:25
updated_at: 2026-10-30T13:07:25
tags: [enemy-deck, card-system, battle-architecture, enemy-hand, per-turn-rebuild]
keywords: [enemy-deck, enemy-hand, CardSystem, BattleController, _enemy_card_systems, EnemyUnit, enemy_ai, decide_plays, effect-resolver, per-turn-rebuild]
problem_patterns: [enemy-card-deck-hosted-outside-unit, enemy-hand-not-accessible-by-effects, enemy-cardsystem-rebuilt-each-turn]
source_sessions: [ses_e74d3d530ffeixDUzVy3ZyzfBY]
project: card
severity: medium
quality_score: 82
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-22-battle-system-redesign-small-deck-energy-speed, 2026-10-16-effect-system-three-layer-hook-chain-architecture]
---

# 敌人牌库 CardSystem 托管架构与手牌交互边界

## Scenario

需要理解或修改敌人出牌机制时，例如：为敌人实现差异化卡组、添加"偷取/查看/破坏敌人手牌"类卡牌效果、让敌人牌库跨回合累积、或排查敌人出牌异常。此时第一个直觉往往是去 `EnemyUnit` 类里找 `deck`/`hand` 字段——但它们并不存在。敌人牌库的托管位置、生命周期和可访问性都与玩家侧不同，若不先摸清这套托管架构，任何针对敌人手牌的改动都会无从下手或改错地方。

## Key Signals

- 在 `EnemyUnit` 中搜索 `deck`/`hand`/`draw_pile` 一无所获，只有 `current_intent`（意图）、血量、能量、槽位等字段。
- `EnemyData` 有 `deck: String = "basic"` 字段，看似卡组类型标识，但 `_get_enemy_deck(_enemy)` 的参数带下划线未使用——该字段目前未生效。
- 效果系统中搜索 `steal`/`peek`/`enemy_hand`/`偷`/`窃`/`窥` 仅命中测试日志和 AI 局部变量，无实际效果代码。
- `BattleController` 内有一个私有 `_enemy_card_systems: Dictionary`（按 `enemy_idx` 索引），无任何公开访问接口。

## Essence

敌人牌库采用**外部托管 + 每回合重建**模式，而非像玩家那样由一个长生命周期的 CardSystem 持有：

1. **托管位置**：牌库/手牌不挂在 `EnemyUnit` 上，而是由 `BattleController._enemy_card_systems[enemy_idx]` 为每个敌人维护一个独立 `CardSystem` 实例。`EnemyUnit` 只承载血量、能量、槽位、意图等战斗状态。
2. **每回合重建**：在敌人选牌阶段（`_on_enemy_select_phase`）对每个存活敌人 `CardSystem.new()` → `initialize_deck(_get_enemy_deck(enemy))` → `draw_cards(5)`，结算后 `_enemy_card_systems.clear()`。即敌人牌库**不跨回合累积**，弃牌堆实际不使用，打出的牌直接回 `draw_pile` 底部。
3. **手牌黑箱边界**：效果系统（`EffectResolver`）全部 34 个 `effect_type` 都作用于 `source`（施法者）自己的 `card_system`，没有任何效果能访问敌人手牌；`_enemy_card_systems` 是私有 Dictionary 且无公开访问接口。玩家只能通过 `intent_damage`、`damage_and_stun_intent` 等效果间接影响敌人**意图**，无法直接操作敌人**手牌**。

核心张力：把牌库托管在控制器而非单位自身，简化了"每回合从预设卡组随机抽牌"的敌人 AI 模型，但牺牲了跨回合牌库状态和手牌交互能力——这是一个"敌人=随机出牌者"与"敌人=完整牌库实体"之间的架构取舍。

## Approach

### 定位敌人牌库代码（无 .tscn 时）

1. `grep -rn "class_name EnemyUnit" scripts/` → 确认敌人单位类（无 deck/hand 字段）。
2. `grep -rn "_enemy_card_systems" scripts/battle/` → 定位牌库托管字典及其生命周期（创建/清空点）。
3. `grep -rn "_get_enemy_deck\|initialize_deck" scripts/battle/battle_controller.gd` → 定位敌人卡组装载入口。
4. `grep -rn "decide_plays\|_pick_best_card" scripts/battle/enemy_ai.gd` → 定位 AI 选牌逻辑。

### 若要修改敌人卡组为差异化

- 修改 `_get_enemy_deck(enemy)`，去掉参数下划线，根据 `enemy.data.deck` 返回不同卡组（当前所有敌人共用同一套 basic 卡组）。

### 若要添加"偷取/查看/破坏敌人手牌"类效果

- 当前架构下无法直接实现，需先打破手牌黑箱边界。备选方向：
  - A. 在 `BattleController` 暴露 `_enemy_card_systems` 的只读访问接口（如 `get_enemy_hand(enemy_idx)`），并在 `EffectResolver` 注入对 `BattleController` 的引用。
  - B. 将敌人 CardSystem 下沉到 `EnemyUnit`（改为单位自持牌库），使效果系统通过 `target.card_system` 统一访问——与玩家侧模型对齐，但需重构每回合重建逻辑。
  - C. 维持黑箱，仅通过意图层交互（当前现状），放弃直接手牌效果。

### 若要让敌人牌库跨回合累积

- 需将 `_enemy_card_systems` 从"每回合重建"改为"战斗开始时创建一次、回合间保留"，并启用弃牌堆流转——接近玩家侧模型。

## Faster Next Time

- 检查敌人牌库/手牌相关需求时，**直接看 `BattleController._enemy_card_systems`**，不要在 `EnemyUnit` 里找牌库字段。
- 判断"某类卡牌效果是否已存在"，直接 `grep -rn "register_effect_handler" scripts/battle/effect_resolver.gd` 拉出全部 effect_type 清单比对，而非逐个关键词盲搜。
- 评估"敌人手牌能否被效果访问"只需确认两点：`_enemy_card_systems` 是否有公开接口 + `EffectResolver` 是否持有控制器引用——两者皆无即不可访问。
- 看到 `_get_enemy_deck(_enemy)` 参数带下划线，立即判定 `enemy.data.deck` 字段未生效，所有敌人共用同一卡组。

## Applicability Boundaries

- **适用**：需要修改敌人卡组差异化、敌人牌库跨回合累积、或新增作用于敌人手牌的卡牌效果时；需要理解敌人出牌完整流程时。
- **不适用**：玩家侧牌库（玩家 CardSystem 是长生命周期、跨回合累积、有效果可直接访问）；纯敌人意图层效果（`intent_damage` 等已有路径，无需触碰牌库托管）。
- **重新评估触发条件**：若引入"敌人作为完整牌库实体"的设计需求（如敌人也会烧牌、洗牌、被偷牌），当前"每回合重建 + 手牌黑箱"架构需整体重构，本经验描述的边界不再成立。

## Evidence or Examples

- `EnemyUnit`（`scripts/systems/enemy_unit.gd`）：无 `deck`/`hand`/`draw_pile` 字段，仅有 `current_intent: Dictionary`、`energy`、`slots` 等。
- 托管字典：`scripts/battle/battle_controller.gd:734` `var _enemy_card_systems: Dictionary = {}`。
- 每回合重建：`battle_controller.gd:236-239` `enemy_cs = CardSystem.new()` → `initialize_deck(...)` → `draw_cards(5)` → `_enemy_card_systems[enemy_idx] = enemy_cs`；结算后 `battle_controller.gd:805` `_enemy_card_systems.clear()`。
- 卡组未差异化：`battle_controller.gd:321` `func _get_enemy_deck(_enemy: EnemyUnit)`，参数 `_enemy` 带下划线未使用；`EnemyData.deck` 字段（`scripts/enemy_data.gd:12`）默认 `"basic"` 但未被读取。
- AI 选牌：`scripts/battle/enemy_ai.gd:7` `decide_plays`，按 `enemy.data.ai_type`（aggressive/defensive/balanced）从 `card_system.get_hand()` 选牌。
- 效果系统全部 34 个 effect_type（`scripts/battle/effect_resolver.gd:498-519` 附近 `register_effect_handler` 调用）：damage、block、heal、draw、search_draw、apply_buff、exhaust_random、discard_random、add_card_to_hand、intent_damage、damage_and_stun_intent 等，均作用于 `source` 自己的 card_system，无任何涉及敌人手牌。
- 结算流程：`battle_controller.gd:764` `_resolve_all_plays`，按 速度↓ → 玩家优先 → 槽位↑ → 敌人索引↑ 排序后依次 `effect_resolver.resolve_effects` + `e_cs.play_card`（敌人牌回 draw_pile 底部）。