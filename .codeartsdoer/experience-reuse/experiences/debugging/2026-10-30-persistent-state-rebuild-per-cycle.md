---
id: 2026-10-30-persistent-state-rebuild-per-cycle
title: 持久化状态不应在周期性流程中重建——敌人牌组每回合重置 Bug
category: debugging
nature: pitfall
created_at: 2026-10-30T16:22:24
updated_at: 2026-10-30T16:22:24
tags: [状态生命周期, 持久化, 牌组管理, 周期性流程, godot]
keywords: [enemy_card_systems, initialize_deck, draw_cards, persistent-state, per-turn-rebuild, card-system-lifecycle, state-recreation, deck-persistence]
problem_patterns: [persistent-state-rebuilt-each-cycle, init-in-periodic-handler, state-loss-between-turns]
source_sessions: [ses_e74db77ecffeNxQ4H3bGBzbWFf]
project: card
severity: medium
quality_score: 83
utility_score: 78
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-30-retroactive-check-code-first-git-assist
  - 2026-10-30-enemy-deck-cardsystem-hosted-per-turn-rebuild
---

# 持久化状态不应在周期性流程中重建——敌人牌组每回合重置 Bug

## Scenario

卡牌游戏中敌人应有持久牌库（类似玩家牌库，打出的牌回牌库，下回合从剩余牌库抽牌）。但敌人的 CardSystem 在每回合的 `_on_enemy_select_phase` 中被重新创建并初始化牌组：

```
enemy_cs = CardSystem.new()
enemy_cs.initialize_deck(_get_enemy_deck(enemy))  # 重新装载完整牌组
enemy_cs.draw_cards(5)
_enemy_card_systems[enemy_idx] = enemy_cs
```

这导致敌人牌组每回合都是全新的（满牌库重新洗牌），而非从上一回合的剩余牌库继续。与杀戮尖塔等游戏中"敌人意图/牌库持久"的设计不符。

## Key Signals

- **症状**：敌人每回合都从完整牌库抽牌，打出的牌不会"消耗"
- **对比线索**：玩家牌库在 `start_battle` 初始化一次，后续回合只 `draw_cards`；敌人却每回合 `initialize_deck`
- **定位**：`grep initialize_deck` 发现敌人调用点在 `_on_enemy_select_phase`（周期性处理），玩家在 `setup_battle`（一次性初始化）
- **设计确认**：向用户确认"敌人牌组应该持久化，每回合从剩余牌库抽牌"

## Essence

**根因**：持久化状态的生命周期管理错误。状态初始化（`initialize_deck`）应只在战斗开始时执行一次，周期性流程（每回合处理）只应执行增量操作（`draw_cards`）。

**通用规则**：区分"一次性初始化"与"周期性更新"。初始化逻辑放在 `start`/`setup` 方法，周期性逻辑放在 `on_turn`/`on_phase` 方法。若周期性方法中出现 `new()` + `initialize()`，几乎必然是状态生命周期错误。

## Approach

1. **识别持久状态**：列出所有应跨回合保持的状态（牌库、buff、累积伤害等）
2. **检查初始化位置**：`grep initialize` / `grep .new()`，确认每个持久状态的初始化只在 `start_battle` / `setup` 中
3. **迁移初始化**：将 `new()` + `initialize()` 从周期性处理移到 `start_battle`
4. **周期性处理只保留增量**：`_on_enemy_select_phase` 只调用 `draw_cards`，不 `initialize_deck`
5. **结算后不销毁**：`_resolve_all_plays` 中不清空 `_enemy_card_systems`（改为在 `start_battle` 清空重建）
6. **验证**：多回合测试，检查敌人牌库数量递减、打出的牌回牌库

## Faster Next Time

- 看到 `on_*_phase` / `on_turn_*` 方法中有 `.new()` + `initialize`，立即怀疑状态生命周期错误
- 检查清单：对每个持久状态，确认 `initialize` 调用点只有一个且在 `start`/`setup` 中
- 对比玩家与敌人的同类状态管理，不对称通常是 Bug 信号
- 设计审查问题："这个状态应该跨回合保持还是每回合重置？"

## Applicability Boundaries

- **适用**：任何有持久状态 + 周期性流程的系统（牌库、库存、buff、累积统计）
- **不适用**：设计上确实需要每回合重置的状态（如本回合临时能量、本回合出牌数）
- **判断标准**：问"这个状态在回合间应该保持还是重置？"——保持则不能在周期性方法中重建

## Evidence or Examples

- 项目：Godot 卡牌游戏，敌人牌组管理
- Bug 提交：`43537845` 修复敌人牌组持久化
- 修复前：`_on_enemy_select_phase` 中每回合 `CardSystem.new()` + `initialize_deck` + `draw_cards(5)`
- 修复后：`start_battle` 中初始化 `_enemy_card_systems`，`_on_enemy_select_phase` 只 `draw_cards`，`_resolve_all_plays` 不清空
- 用户确认："敌人牌组应该持久化，每回合从剩余牌库抽牌"