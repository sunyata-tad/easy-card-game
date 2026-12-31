---
id: 2026-10-31-cross-context-transform-residue-rotation
title: 跨 UI 上下文的变换残留导致卡牌倾斜显示
category: debugging
nature: pitfall
created_at: 2026-10-31T04:41:08
updated_at: 2026-10-31T04:45:38
tags: [godot, ui, transform, rotation, animation, cross-context]
keywords: [rotation_degrees, transform residue, fan layout, resolve animation, pivot_offset, scale, reparent, card display]
problem_patterns: [cross-context-state-contamination, transform-not-reset, visual-defect-from-prior-context]
source_sessions: [ses_e71841063ffehPqnn5MSw9WXEW]
project: card
severity: high
quality_score: 88
utility_score: 95
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences: [2026-10-31-file-communication-test-driver-replace-image-recognition, 2026-10-30-ui-node-pool-reclaim-reparent-reuse]
---

# 跨 UI 上下文的变换残留导致卡牌倾斜显示

## Scenario

在卡牌游戏中，同一卡牌节点会在多个 UI 上下文中复用：手牌扇形排列 → 装载到骰子（飞入动画）→ 结算动画（屏幕中央展示）。每个上下文会设置不同的变换属性（position、scale、rotation_degrees、pivot_offset）。当节点从一个上下文进入下一个上下文时，如果新上下文的定位函数没有重置所有变换属性，旧上下文的变换值会残留，导致显示异常。

典型症状：结算动画期间卡牌应水平居中显示，实际却呈倾斜角度（如 -9.0°）。

## Key Signals

1. **视觉信号**：截图分析发现卡牌"呈倾斜角度"显示，而非预期的水平显示。
2. **数据信号**：通过测试驱动 inspect 卡牌节点，发现 `rotation_degrees = -9.0`，与手牌扇形布局的旋转角度一致。
3. **误导线索**：最初怀疑是位置计算错误（pivot_offset、scale、global_position 公式），但 inspect 显示这些值都正确，只有 rotation 残留。
4. **关键 inspect 命令**：`inspect("battle_controller/ui_controller/_dice_card_nodes/0", ["rotation", "rotation_degrees", "scale", "pivot_offset", "global_position"])`。

## Essence

**根因链**：手牌扇形布局设置 `card_node.rotation_degrees = layout.rotation`（如 -9.0°）→ `_fly_card_to_dice` 将卡牌 reparent 到 root_node 并设置 scale/position/modulate，但**不重置 rotation** → `show_resolve_animation` 设置 visible/z_index/position/scale/pivot_offset/modulate，也**不重置 rotation** → 结算动画期间卡牌带着 -9.0° 旋转显示。

**本质**：节点复用时，变换属性（rotation、scale、modulate、pivot_offset 等）是**跨上下文残留**的状态。重新定位函数必须**显式重置所有变换属性**，不能假设它们是默认值。

## Approach

1. **定位**：用测试驱动 inspect 怀疑节点，列出所有变换属性（`rotation_degrees`、`scale`、`pivot_offset`、`modulate`、`position`、`global_position`）。
2. **对比预期**：对照每个属性的预期值，找出非默认且非预期的残留值。
3. **追溯来源**：grep 搜索设置该属性的代码位置，确认是哪个上游上下文设置的。
4. **修复**：在重新定位函数开头，显式重置所有变换属性到默认值（`rotation_degrees = 0.0`、`scale = Vector2.ONE`、`modulate = Color.WHITE` 等），再设置本上下文需要的值。
5. **验证**：截图对比修复前后，确认视觉异常消失。

## Faster Next Time

- **检查清单**：任何节点复用/重新定位函数，检查是否重置了 `rotation_degrees`、`scale`、`modulate`、`pivot_offset`。这是最容易遗漏的 4 个变换属性。
- **早期信号**：截图分析提到"倾斜"、"旋转"、"角度"等词时，第一时间 inspect `rotation_degrees`。
- **诊断命令**：`inspect(node_path, ["rotation_degrees", "rotation", "scale", "pivot_offset", "modulate", "position", "global_position", "visible"])` 一次获取所有变换属性。
- **反模式**：不要反复猜测位置公式打补丁。先 inspect 实际值，定位是哪个属性残留，再针对性修复。

## Applicability Boundaries

- **适用**：Godot/Unity 等引擎中节点复用跨多个 UI 上下文（手牌→骰子→结算、装备槽→角色展示→商店预览等）。
- **适用**：任何涉及 reparent + 重新定位的场景，变换属性都可能残留。
- **不适用**：节点每次都新建（无复用），不存在残留问题。
- **不适用**：变换属性由 Tween 动画管理且动画完成时会归位的情况。

## Evidence or Examples

- **项目实例**：`scripts/battle/ui_controller.gd` 中 `show_resolve_animation`（第 1709 行）添加 `card_node.rotation_degrees = 0.0` 修复结算动画卡牌倾斜。
- **上游设置点**：`ui_controller.gd:372` `card_node.rotation_degrees = layout.rotation`（手牌扇形布局）。
- **inspect 实测值**：`rotation_degrees = -9.0`，`scale = (0.15, 0.15)`，`pivot_offset = (80, 210)`，`global_position = (72.5, 60.4)`。
- **验证**：修复后 analyzeImage 分析截图确认"卡牌水平显示，无倾斜/旋转"。