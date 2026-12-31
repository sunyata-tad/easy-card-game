---
id: 2026-10-30-resource-check-remaining-vs-current
title: 资源装载检查应基于剩余可用量而非当前总量——装载卡牌能量检查 Bug
category: debugging
nature: pitfall
created_at: 2026-10-30T16:38:12
updated_at: 2026-10-30T16:55:19
tags: [资源检查, 剩余量, 装载限制, 能量系统, godot, archived-merged]
keywords: [load_card_to_dice, remaining-energy, current-energy, resource-check, cumulative-cost, allocated-resource, capacity-check, energy-dots, dice-load]
problem_patterns: [resource-check-uses-total-not-remaining, multi-item-load-exceeds-capacity, cumulative-allocation-not-tracked]
source_sessions: [ses_e741efbbcffeaKADHGRBnTMXOo]
project: card
severity: medium
quality_score: 78
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-30-deferred-deduction-precheck-residual
  - 2026-10-29-energy-dots-three-state-display
  - 2026-10-22-battle-system-redesign-small-deck-energy-speed
---

# 资源装载检查应基于剩余可用量而非当前总量——装载卡牌能量检查 Bug

> **已归档（合并）**：本经验已合并入 `debugging/2026-10-30-deferred-deduction-precheck-residual.md`（主文件）。主文件已吸收本文件的"两类实现对比（实时扣减 vs 累计计算）"与"取消装载回退"内容。归档原因：与主文件为同一问题模式（load_card_to_dice 检查当前能量而非剩余能量导致超额装载），problem_patterns 与 keywords 高度重叠，引用同一项目实例（修复提交 1a9881c3）。主文件 quality_score 91（S 级）更高且更精炼。保留本文件作为合并来源记录。

## Scenario

卡牌游戏中有能量系统，玩家将卡牌装载到骰子槽位。每张卡牌有 cost，装载时应检查能量是否足够。但 `load_card_to_dice` 方法检查的是**当前能量**（`player.energy`）而非**剩余可用能量**（当前能量 - 已装载卡牌总 cost）。

这导致玩家可以装载总 cost 超过能量的多张卡牌：第一张 cost=3（能量 5 ≥ 3 ✓）、第二张 cost=3（能量 5 ≥ 3 ✓，但实际剩余只有 2）、第三张 cost=2（能量 5 ≥ 2 ✓，但实际剩余只有 0）——三张总 cost=8 远超能量 5，但每次检查都通过。

## Key Signals

1. **症状**：玩家可装载总 cost 超过能量的多张卡牌，结算时能量为负或逻辑异常。
2. **误导性检查**：`if card.cost <= player.energy:` 看似正确——但 `player.energy` 是当前能量上限，不是扣除已装载卡牌后的剩余量。
3. **定位线索**：`grep load_card_to_dice` 找到装载方法，检查其能量判断条件；`grep loaded_cards\|dice_cards` 找到已装载卡牌列表。
4. **对比参照**：类似系统（如费用支付）通常检查"当前余额 - 已分配 ≥ 本次开销"，而非"当前余额 ≥ 本次开销"。

## Essence

**根因**：多步资源分配中，每一步的容量检查应基于**剩余可用量**（总量 - 已分配），而非**当前总量**。当前总量在多步分配中不变（只有结算时才扣减），导致每一步都通过检查但总和超限。

**通用规则**：任何"逐步分配有限资源"的场景：
- **正确**：`remaining = capacity - sum(allocated); if cost <= remaining: allocate()`
- **错误**：`if cost <= capacity: allocate()`（capacity 不随分配递减，每步都通过）

**两类实现**：
1. **实时扣减**：每次分配立即从 capacity 扣减（`capacity -= cost`），后续检查 `cost <= capacity` 自然正确——但需在取消分配时回退。
2. **累计计算**：capacity 不变，每次检查 `cost <= capacity - sum(allocated)`——无需回退逻辑，但每次需遍历已分配列表求和。

## Approach

1. **定位资源检查点**：`grep load_card\|allocate\|assign` 找到所有资源分配方法。
2. **检查判断条件**：确认条件使用的是"当前总量"还是"剩余可用量"。
3. **计算剩余量**：`var allocated_cost = 0; for card in loaded_cards: allocated_cost += card.cost; var remaining = player.energy - allocated_cost`。
4. **修正检查**：`if card.cost <= remaining:` 替代 `if card.cost <= player.energy:`。
5. **取消装载回退**：若采用实时扣减模式，取消装载时需回退能量（`player.energy += card.cost`）；若采用累计计算模式，从 `loaded_cards` 移除即可。
6. **验证**：测试装载多张卡牌，确认总 cost 超过能量时被拒绝；取消装载一张后可装载新的卡牌。

## Faster Next Time

- **多步分配检查清单**：对任何"逐步分配有限资源"的方法，确认检查条件基于剩余量而非总量。
- **grep 判断条件**：`grep "cost.*energy\|cost.*mana\|cost.*resource"` 找到资源检查点，确认变量是"当前总量"还是"剩余可用量"。
- **总量不变即 Bug 信号**：若检查条件中的变量在多次分配间不变（只有结算时才扣减），几乎必然是"检查总量而非剩余量"的 Bug。
- **测试用例**：装载总 cost 刚好超过能量的多张卡牌（如能量 5，装载 cost=3+3=6），确认第二次被拒绝。

## Applicability Boundaries

- **适用**：任何逐步分配有限资源且每步检查容量的场景（能量/法力/负重/容量/预算分配）；资源总量在分配过程中不变、仅结算时扣减的模式。
- **不适用**：单次分配（只装载一件，无需累计）；实时扣减模式（每次分配立即扣减总量，检查自然正确）；资源无上限（无需容量检查）。
- **判断标准**：问"这个检查变量在多次分配间会变吗？"——不变则需改为剩余量计算。

## Evidence or Examples

本项目（Godot 卡牌游戏 `card`）的修复实例：

- **Bug 方法**：`load_card_to_dice(card, dice_slot)` 中 `if card.cost > player.energy: return false`——检查当前能量而非剩余能量。
- **症状**：能量 5 时可装载 cost=3+3+2=8 的三张卡牌，每次检查 `cost <= 5` 都通过。
- **修复提交**：`1a9881c3` 改为计算已装载卡牌总 cost：`var allocated = 0; for c in _loaded_dice_cards: allocated += c.cost; if card.cost > player.energy - allocated: return false`。
- **验证**：`test_dice_fill` 测试通过，确认总 cost 超过能量时被拒绝。