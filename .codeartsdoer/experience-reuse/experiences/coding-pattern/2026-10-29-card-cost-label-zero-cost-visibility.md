---
id: 2026-10-29-card-cost-label-zero-cost-visibility
title: 卡牌费用角标对 0 费卡隐藏的可见性陷阱——visible = cost > 0 导致免费卡无费用指示
category: coding-pattern
nature: pitfall
created_at: 2026-10-29T20:18:45
updated_at: 2026-10-29T21:52:35
tags: [godot, card-cost, cost-label, visibility, zero-cost, ui-bug, card-game]
keywords: 卡牌费用, 费用角标, CostLabel, cost, visible, 0费卡, 免费卡, 零费用, 可见性, visibility, 条件隐藏, Godot, Label, 角标
problem_patterns: 0费卡的费用角标不显示, visible = cost > 0 条件导致cost为0时Label隐藏, 玩家无法确认免费卡确实免费
source_sessions: ses_e7dd8b4d0ffetvlcmF2i0tPtQ0
project: card
severity: low
quality_score: 80
hit_count: 1
last_hit_at: 2026-11-01T22:21:31
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-22-card-numerical-balance-formula-linear-scaling, 2026-10-22-battle-system-redesign-small-deck-energy-speed, 2026-10-29-energy-dots-three-state-display]
---

# 卡牌费用角标对 0 费卡隐藏的可见性陷阱——visible = cost > 0 导致免费卡无费用指示

## Scenario
卡牌左上角有费用角标（深色背景圆 + 金色边框 + 数字），显示该卡的能量费用。实现时用 `cost_label.visible = card.cost > 0` 控制显隐，意图是 "0 费卡不显示费用"。但这导致 0 费卡完全没有费用指示，玩家看到一张没有角标的卡无法区分 "这是 0 费免费卡" 还是 "费用角标加载失败/未渲染"。正确的做法是 0 费卡也显示角标，数字显示 0，让玩家明确确认免费。

## Key Signals
- 0 费卡左上角空白，无任何费用指示。
- 代码中费用角标可见性写为 `cost_label.visible = card.cost > 0` 或 `cost_label.visible = card.cost != 0`。
- 玩家反馈 "这张卡到底要不要能量" 无法从 UI 直接判断。

## Essence
**可见性条件 `visible = cost > 0` 混淆了 "值为 0" 与 "无此属性"**。费用是每张卡都有的属性（包括 0），0 是有意义的值而非缺失。隐藏 0 费角标剥夺了玩家确认 "免费" 的视觉锚点。正确做法：费用角标始终可见，数字直接显示 `cost`（包括 0）；只有当卡牌确实没有费用概念（如某些特殊卡类型）时才隐藏。

区分两种语义：
- `cost == 0`：有费用属性，值为 0 → **显示角标，数字为 0**
- `cost == null / 属性不存在`：无费用概念 → 隐藏角标

## Approach
1. 费用角标容器（背景圆 + 边框 + Label）默认 `visible = true`，不按 cost 值条件隐藏。
2. 设置费用时直接 `cost_label.text = str(card.cost)`，0 费卡显示 "0"。
3. 仅当卡牌类型本身无费用概念时（如事件卡、无费用特殊卡），才设 `cost_label.visible = false`，且该判断基于卡牌类型而非 cost 数值。
4. 视觉上可对 0 费角标做弱化处理（如数字颜色偏暗）以区分付费卡，但不可完全隐藏。

```gdscript
# 错误：0 费卡角标消失
cost_label.visible = card.cost > 0
cost_label.text = str(card.cost)

# 正确：0 费卡显示 "0"
cost_label.visible = card.has_cost  # 基于属性存在性，非数值
cost_label.text = str(card.cost)
# 可选：0 费弱化
cost_label.add_theme_color_override("font_color",
    Color("#999999") if card.cost == 0 else Color("#F0CC4C"))
```

## Faster Next Time
- 代码审查时搜索 `visible = .* > 0` / `visible = .* != 0` 模式，检查被隐藏的 UI 元素是否承载 "值为 0" 的有意义信息。
- 设计原则：数值型 UI 元素的可见性应基于 "属性是否存在" 而非 "数值是否为 0"；0 是有效值。
- 若产品确实要求 0 费卡不显示角标，应在需求中明确并加注释说明意图，避免被误判为 bug。

## Applicability Boundaries
- 适用于所有数值型 UI 指示器（费用、伤害、护甲、层数等），0 是有意义的展示值。
- 不适用于 "无此属性" 语义的场景（如卡牌无护甲时不显示护甲栏），此时隐藏是正确的——关键在于区分 "值为 0" 与 "属性不存在"。
- Godot Label 的 `visible` 属性是引擎保证的行为，非实现细节。

## Evidence or Examples
- 本项目（card）卡牌 `Card.tscn` 左上角费用角标：深色背景圆 + 金色边框 + Label（字号 22），修复前 `visible = card.cost > 0`，修复后始终可见。
- 卡牌数值平衡公式见 `architecture/2026-10-22-card-numerical-balance-formula-linear-scaling`（cost 作为卡牌强度的系数）。
- 能量系统见 `architecture/2026-10-22-battle-system-redesign-small-deck-energy-speed`，0 费卡在该系统中可免费打出。