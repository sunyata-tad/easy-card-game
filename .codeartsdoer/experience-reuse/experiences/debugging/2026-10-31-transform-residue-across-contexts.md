---
id: 2026-10-31-transform-residue-across-contexts
title: 节点复用时变换属性跨上下文残留导致显示异常
category: debugging
nature: pitfall
created_at: 2026-10-31T17:27:28
updated_at: 2026-10-31T17:27:28
tags: [transform-residue, node-reuse, rotation-degrees, visual-bug, context-switch]
keywords: [变换残留, rotation_degrees未重置, 节点复用, 跨上下文, 手牌扇形布局, 结算动画倾斜, 显示异常]
problem_patterns: [变换属性跨上下文残留, 节点复用未重置变换]
source_sessions: [unknown]
project: card
severity: medium
quality_score: 86
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences: []
---

# 节点复用时变换属性跨上下文残留导致显示异常

## Scenario

卡牌节点在多个UI上下文间复用：手牌区用扇形布局（每张卡有不同 `rotation_degrees`，如 -9.0°），结算动画将卡牌移到屏幕中央展示。结算时卡牌显示倾斜，而非正向。卡牌节点是同一个实例，从一个上下文带入下一个上下文。

此模式普遍存在于：UI元素复用、对象池、场景切换未重建节点的情况。

## Key Signals

1. **视觉症状**：结算动画中卡牌倾斜，倾斜角度恰好等于手牌扇形布局分配的旋转角。
2. **误导信号**：最初怀疑结算动画代码设置了旋转，检查发现动画代码未动 `rotation_degrees`。
3. **关键观察**：打印卡牌进入结算动画时的 `rotation_degrees`，发现是手牌布局设置的值，未被重置。

## Essence

节点复用时，变换属性（`rotation_degrees`、`scale`、`position`、`pivot_offset`）从一个上下文带入下一个上下文。新上下文的代码只设置它关心的属性，未显式重置其他属性，导致残留变换影响显示。

根因：`show_resolve_animation` 只设置 `position`，未重置 `rotation_degrees`，手牌扇形布局的 -9.0° 带入结算动画。

这是"上下文切换未清理"的通用模式：每个上下文假设节点处于默认状态，但前一上下文可能已修改状态。

## Approach

1. **识别节点复用点**：grep 所有将同一节点用于不同视觉上下文的位置（如手牌→结算、对象池取出→使用）。
2. **列出每个上下文设置的变换属性**：position、rotation、scale、pivot_offset、modulate 等。
3. **在进入新上下文时显式重置所有变换属性**，而非只设置当前需要的：
   ```gdscript
   # 进入结算动画前重置
   card_node.rotation_degrees = 0.0
   card_node.scale = Vector2.ONE
   # position 由动画设置
   ```
4. **封装"重新定位"函数**：每个上下文入口调用统一的 reset 函数，避免遗漏属性。

## Faster Next Time

- **复用节点必查变换残留**：凡节点跨视觉上下文复用，进入新上下文前打印 `rotation_degrees`/`scale`/`position`，确认是否为默认值。
- **重置而非设置**：新上下文代码应"重置所有变换"再"设置需要的变换"，而非只设置。
- **属性清单检查**：Node2D/Control 的变换属性集固定（position/rotation/scale/pivot_offset），逐个核对是否重置。

## Applicability Boundaries

- 适用：节点复用、对象池、UI元素跨上下文展示、场景切换未重建节点
- 不适用：每次新建节点的场景（新节点变换默认）、变换属性确实需要跨上下文保留的场景

## Evidence or Examples

- 项目文件：`scripts/battle/ui_controller.gd` 的 `show_resolve_animation`
- 修复：在 `show_resolve_animation` 开头添加 `card_node.rotation_degrees = 0.0`
- 后续改进：卡牌从骰子位置飞入屏幕正中央，来源效果面板分左右，飞入前统一重置变换
- 倾斜角度 -9.0° 来自手牌扇形布局 `card_node.rotation_degrees = hand_index * angle_step`