---
id: 2026-10-08-godot-control-size-excludes-scale-custom-marker
title: "Godot Control.size 不含 scale 变换：自定义标记框/指示器需手动乘以缩放系数"
category: coding-pattern
nature: pitfall
created_at: 2026-10-08T01:35:57
updated_at: 2026-10-08T01:35:57
tags: [Godot, Control.size, scale, marker, indicator, custom draw, bounding box]
keywords: [Godot 4, Control.size, Control.scale, node scale, marker rect, selection indicator, custom UI draw, bounding box, visual size, layout size, scale transformation, target marker, hover scale]
problem_patterns: [custom-marker-smaller-than-scaled-node, control-size-excludes-scale-transform, indicator-not-following-node-scale]
source_sessions: [ses_ee8966032ffeCqB8s7q2C7HW6m]
project: card
severity: medium
quality_score: 86
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences: []
---

# Godot Control.size 不含 scale 变换：自定义标记框/指示器需手动乘以缩放系数

## Scenario

在 Godot 4 中为可缩放的 Control 节点（如敌人卡片，悬浮时 scale 放大）绘制自定义 UI 标记框、选中指示器或瞄准框。标记框在每帧 `_process` 中同步目标节点的 `global_position` 和 `size`。

## Key Signals

- 标记框/指示器在目标节点未缩放时位置和大小正确
- 目标节点因交互（如鼠标悬浮）触发 `scale` 变化后，标记框明显比实际渲染的节点小
- 标记框位置正确（跟随 `global_position`），但尺寸不跟随缩放
- 根因：`Control.size` 返回的是布局尺寸（layout size），**不包含** `scale` 变换；实际视觉包围盒应为 `size * scale`

## Essence

Godot 4 的 `Control.size` 属性只反映布局系统分配的尺寸，`scale` 是一个独立的变换属性。当节点被缩放后，`size` 不变，但实际渲染尺寸是 `size * scale`。任何手动同步尺寸的自定义绘制代码（标记框、指示器、选中框、瞄准线起终点等）都必须用 `size * scale` 计算视觉包围盒，而非直接使用 `size`。

## Approach

1. **识别所有手动同步目标节点尺寸的代码**：搜索 `marker.size = target.size`、`rect.size = node.size` 等模式
2. **计算缩放后尺寸**：`var scaled_size: Vector2 = target_node.size * target_node.scale`
3. **用缩放尺寸替换所有引用**：标记框 size、标签居心位置、碰撞检测边界等
4. **检查派生计算**：如标签居中 `position + size / 2` 也需改用 `scaled_size / 2`
5. **验证**：缩放目标节点，确认标记框完全覆盖渲染区域

```gdscript
# 错误：标记框不跟随缩放
marker_rect.size = target_node.size
label.position = target_node.position + target_node.size / 2

# 正确：乘以 scale
var scaled_size: Vector2 = target_node.size * target_node.scale
marker_rect.size = scaled_size
label.position = target_node.position + scaled_size / 2
```

## Faster Next Time

- 搜索 `\.size\b` 且同一代码块中存在 `\.scale\b` 的引用，检查是否遗漏乘法
- 在添加任何自定义标记/指示器时，先确认目标节点是否会动态缩放；若会，从一开始就用 `size * scale`
- 验证方法：在运行时给目标节点设一个非 1.0 的 scale，目视确认标记框是否匹配

## Applicability Boundaries

- **适用**：Godot 4 中手动同步 Control 节点尺寸的自定义绘制代码（ColorRect 标记框、Label 位置、draw_* 回调中的边界计算）
- **适用**：目标节点存在动态 scale 变换（悬浮放大、选中缩放、动画缩放等）
- **不适用**：使用 Godot 内置布局容器（VBoxContainer/HBoxContainer）自动管理的子节点，容器会处理布局尺寸
- **不适用**：目标节点 scale 恒为 (1,1) 的场景
- **注意**：`scale` 是 Vector2，支持非均匀缩放；`size * scale` 逐分量相乘，正确处理非均匀情况

## Evidence or Examples

- 项目 `card` 中 `scripts/ui/target_marker.gd`：敌人悬浮时 `scale` 从 1.0 变为 ~1.12，金色标记框（ColorRect）比放大的敌人小一圈
- 修复 commit `82884c40`：
  ```diff
  +var scaled_size: Vector2 = target_node.size * target_node.scale
   marker_rect.global_position = target_node.global_position
  -marker_rect.size = target_node.size
  +marker_rect.size = scaled_size
  -label.global_position = target_node.global_position + target_node.size / 2 - Vector2(16, 16)
  +label.global_position = target_node.global_position + scaled_size / 2 - Vector2(16, 16)
  ```
- 同一 fix 中标签居中位置也需同步修改，否则剑图标偏移到未缩放时的中心