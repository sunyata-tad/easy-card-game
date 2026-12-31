---
id: 2026-10-30-godot-vbox-separation-floating-ui-overlap-geometry
title: Godot VBoxContainer 垂直堆叠子节点与上方浮动 UI 的几何不重叠条件
category: coding-pattern
nature: pitfall
created_at: 2026-10-30T17:18:55
updated_at: 2026-10-30T17:18:55
tags: [godot, vboxcontainer, layout, separation, floating-ui, overlap, boundary-clamp]
keywords: [godot, vboxcontainer, separation, theme_override_constants, floating-ui, overlap, occlusion, position, offset_top, boundary-clamp, viewport]
problem_patterns: [vertical-stack-floating-ui-occlusion, container-separation-too-small, ui-overflow-screen-edge]
source_sessions: [ses_e7400d9c7ffe38Dl2jZXaly7mR]
project: card
severity: medium
quality_score: 84
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-29-energy-dots-three-state-display, 2026-10-28-godot-container-type-switch-size-flags-direction]
---

# Godot VBoxContainer 垂直堆叠子节点与上方浮动 UI 的几何不重叠条件

## Scenario
在 Godot 4 中使用 VBoxContainer 垂直堆叠多个角色槽位（如敌人列表），每个槽位上方通过脚本手动 `position` 定位一个浮动 UI 元素（如骰子栏，高度约 42px，距槽位顶部 8px）。当容器 `separation` 较小（如 10px）时，下一个槽位的浮动 UI 会向下侵入当前槽位，遮挡其 HP 条、能量圆点、buff 栏等关键信息。同类问题也会出现在友方区域；浮动 UI 宽度大于容器宽度时还会向屏幕外侧溢出。

## Key Signals
- 多个垂直堆叠的角色槽位中，从第二个起，上一个槽位的下半部分（HP 条/能量圆点/buff 栏）被遮挡或不可见。
- 浮动 UI 元素通过 `bar.position = Vector2(...)` 手动定位在槽位正上方，未作为容器子节点参与布局流。
- 容器 `theme_override_constants/separation` 远小于浮动 UI 高度。
- 浮动 UI 宽度大于容器宽度时，元素向容器外侧溢出屏幕边缘（部分不可见）。

## Essence
VBoxContainer 的 `separation` 只控制相邻子节点之间的间距，**不感知**通过 `position` 手动定位的浮动 UI 元素。当浮动 UI 位于子节点上方、高度为 H、距槽位顶部间隙为 G 时，相邻子节点的浮动 UI 顶部相对当前子节点底部的偏移 = `separation - (H + G)`。若该值为负，浮动 UI 向下侵入当前子节点 `(H + G - separation)` 像素。

**几何不重叠条件**：`separation >= H + G`（浮动 UI 高度 + 距槽位顶部间隙）。实践中取 `separation = H + G + safety_margin`（如 2px 安全余量）。

此外，最顶部子节点的浮动 UI 会向上超出容器顶部，需将容器 `offset_top` 下移至少 `H + G` 像素为其留出空间。

水平方向：浮动 UI 宽度若超过容器宽度，会向容器外侧溢出。需在定位函数中对 x 坐标做屏幕边界 clamp：`x = clamp(x, margin, viewport_width - bar_width - margin)`。

## Approach
1. 测量浮动 UI 元素的实际高度 H（如骰子栏 42px）和距槽位顶部的间隙 G（如 8px）。
2. 计算不重叠的最小 separation：`min_sep = H + G`，取 `separation = min_sep + 2`（安全余量）。
3. 设置容器 `theme_override_constants/separation = separation`。
4. 将容器 `offset_top` 下移 `H + G` 像素，为最顶部子节点的浮动 UI 留出顶部空间。
5. 在浮动 UI 定位函数中增加水平边界 clamp，防止宽度超出容器时溢出屏幕：
   ```gdscript
   var vp := get_viewport_rect().size
   var clamped_x := clampf(target_x, 4.0, vp.x - bar_width - 4.0)
   bar.position = Vector2(clamped_x, target_y)
   ```
6. 对同类容器（如友方区域）做预防性调整：即使当前只有一个子节点，也按相同 separation 设置，避免未来新增子节点时重现遮挡。

## Faster Next Time
- 看到"垂直堆叠 + 上方浮动 UI"布局时，第一时间计算 `separation >= 浮动UI高度 + 间隙`，而非先截图再试数值。
- 区分浮动 UI 是通过 `position` 手动定位（不参与容器流，会出本问题）还是作为容器子节点（参与流，容器自动预留空间）。
- 任何手动 `position` 定位的 UI 元素，都应附带屏幕边界 clamp；宽度大于容器时尤其必要。
- Code review 检查点：容器 separation 是否小于其子节点上方任何浮动 UI 的高度；最顶部子节点的浮动 UI 是否有顶部留白。

## Applicability Boundaries
- 适用：Godot 3/4 中 VBoxContainer/HBoxContainer 堆叠子节点 + 脚本手动 `position` 定位浮动 UI 于子节点外侧（上方/下方/左/右）。
- 不适用：浮动 UI 作为容器子节点参与布局流（容器会自动为其预留空间）；或使用 MarginContainer/锚点布局而非手动 position。
- 不适用：仅单个子节点无相邻遮挡问题（但仍需检查浮动 UI 是否溢出屏幕边缘）。
- 限制：本经验基于静态布局推导，未做运行时验证（Godot CLI 不在 PATH）；若子节点高度动态变化或容器使用 `alignment` 居中，需额外验证顶部/底部余量是否充足。

## Evidence or Examples
- 项目 card 中 `scenes/BattleScene.tscn`：EnemyArea（VBoxContainer，宽 64px）原 separation=10，敌人骰子栏高 42px、距槽位顶部 8px。相邻敌人骰子栏向下侵入上一敌人 40px，遮挡 HP 条/能量圆点/buff 栏。
- 修复：separation 10→52（42+8+2），offset_top 50→60。PlayerArea 同步 separation 2→52 预防多友方。
- `scripts/battle/ui_controller.gd` 的 `_position_bar_above` 增加水平 clamp 到 `[4, vp.x - bar_w - 4]`，修复玩家骰子栏宽 122px 超出玩家区 64px 向左溢出屏幕约 23px 的问题。
- 来源经验：2026-10-29-energy-dots-three-state-display（能量圆点三态显示，同属 ActorSlot 内部 UI）。