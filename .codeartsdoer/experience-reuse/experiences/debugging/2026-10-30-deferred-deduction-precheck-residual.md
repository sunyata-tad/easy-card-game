---
id: 2026-10-30-deferred-deduction-precheck-residual
title: 延迟扣减场景下的前置检查必须使用剩余量而非当前量
category: debugging
nature: pitfall
created_at: 2026-10-30T16:22:24
updated_at: 2026-10-30T16:55:19
tags: [延迟扣减, 前置检查, 能量系统, 资源校验, godot, 累计分配, 实时扣减]
keywords: [load_card_to_dice, can_afford, spend_energy, residual-energy, deferred-deduction, precheck, multi-slot, energy-check, remaining-vs-current, cumulative-cost, allocated-resource, capacity-check, real-time-deduct, accumulate-calc]
problem_patterns: [precheck-uses-current-not-residual, delayed-deduction-overcommit, multi-step-resource-validation, resource-check-uses-total-not-remaining, multi-item-load-exceeds-capacity, cumulative-allocation-not-tracked]
source_sessions: [ses_e74db77ecffeNxQ4H3bGBzbWFf, ses_e741efbbcffeaKADHGRBnTMXOo]
project: card
severity: high
quality_score: 91
utility_score: 85
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-30-resource-check-remaining-vs-current
  - 2026-10-30-retroactive-check-code-first-git-assist
---

# 延迟扣减场景下的前置检查必须使用剩余量而非当前量

## Scenario

多槽位出牌系统中，玩家可以装载多张卡牌到骰子槽位，能量在最终确认出牌（confirm_player_plays）时才统一扣减，而非装载时即时扣减。装载函数 `load_card_to_dice` 中有能量检查 `can_afford(card.cost)`，但检查的是 `player_manager.energy`（当前能量），未考虑已装载但尚未扣减的卡牌总消耗。

结果：能量=5 时，可装载两张 cost=3 的卡牌（每次检查 5≥3 通过），确认出牌时第一张扣减成功（5→2），第二张本应失败但已进入结算队列，导致第二张卡牌免费打出。

## Key Signals

- **症状**：玩家能装载总 cost 超过当前能量的多张卡牌
- **复现条件**：多槽位 + 延迟扣减 + 装载时检查当前量
- **定位线索**：`load_card_to_dice` L675 检查 `can_afford(card.cost)`，而 `spend_energy` 在 `confirm_player_plays` 中才调用
- **数值验证**：能量=5，装载 cost=3 卡牌两次，两次检查都通过（5≥3），但总 cost=6>5

## Essence

**根因**：前置检查的"参考量"与实际扣减的"执行时机"不匹配。当扣减延迟到批量确认时，每次前置检查必须减去此前已累积的待扣减量，即检查**剩余量**而非**当前量**。

**核心公式**：`剩余量 = 当前量 - 已装载卡牌总cost`，前置检查应为 `can_afford(card.cost)` 作用于剩余量。

**通用约束**：任何"先累积操作、后批量扣减"的设计（购物车、多步表单、批量提交），每一步的前置校验都必须考虑此前已累积的待扣减量，否则会出现超额提交。

**两类实现**：
1. **实时扣减**：每次分配立即从 capacity 扣减（`capacity -= cost`），后续检查 `cost <= capacity` 自然正确——但需在取消分配时回退（`capacity += cost`）。
2. **累计计算**（本例采用）：capacity 不变，每次检查 `cost <= capacity - sum(allocated)`——无需回退逻辑，但每次需遍历已分配列表求和。

## Approach

1. **识别延迟扣减模式**：检查"装载/添加"与"扣减/提交"是否分离在不同函数中
2. **计算剩余量**：在装载检查处，遍历已装载项求和，`剩余量 = 当前量 - 已装载总消耗`
3. **修改检查**：`can_afford(card.cost)` → `剩余量 >= card.cost`
4. **UI 同步**：若 UI 显示剩余能量，也应用剩余量而非当前量
5. **验证**：编写测试装载多张卡牌，总 cost 超过能量，确认第二张装载失败

## Faster Next Time

- 看到"装载/暂存"与"确认/提交"分离的设计，立即检查前置校验是否考虑已累积量
- 检查清单：`grep can_afford` / `grep spend` / `grep check.*cost`，确认检查点与扣减点的"参考量"一致
- 数值边界测试：装载总 cost 恰好等于能量、恰好超过1点的用例
- 代码审查信号：任何 `check(current_value)` 紧邻 `deferred_deduct()` 的模式都需警惕

## Applicability Boundaries

- **适用**：多步操作 + 批量扣减的资源系统（能量、金钱、配额、库存）
- **不适用**：即时扣减（装载即扣减），此时当前量就是剩余量
- **不适用**：单槽位系统（无累积，每次检查即最终检查）

## Evidence or Examples

- 项目：Godot 卡牌游戏，多骰子槽位出牌
- Bug 提交：`1a9881c3` 修复装载卡牌能量检查
- 修复前：`if bc and not bc.player_manager.can_afford(card.cost):` （检查当前能量）
- 修复后：计算 `var remaining = bc.player_manager.energy`，遍历 `_dice_cards` 减去已装载卡牌 cost，再 `can_afford` 检查 remaining
- 验证测试：`test_resolve_flow.gd` 确认能量扣减 5 → 3（差2，cost=2）正确