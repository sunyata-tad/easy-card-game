---
id: 2026-10-29-card-pivot-bottom-center-fan-layout-math
title: 卡牌 pivot 设在底边中点的扇形手牌布局数学——pivot_offset/底边坐标/旋转弧线与 HandArea 高度计算
category: coding-pattern
nature: technique
created_at: 2026-10-29T18:28:48
updated_at: 2026-10-29T18:47:11
tags: [card-game, pivot, fan-layout, rotation, godot, ui-math]
keywords: 卡牌, pivot_offset, 底边中点, 扇形布局, 手牌, HandArea, 旋转, 弧线, position, size, Godot, Control, 卡牌底部坐标, 布局数学, get_rect
problem_patterns: 卡牌旋转后位置计算错误, HandArea高度不足以容纳旋转后的卡牌, 卡牌底部坐标误用position.y
source_sessions: ses_e78d4b5a9ffeymjD5UB9VfXpSK
project: card
severity: low
quality_score: 80
hit_count: 15
last_hit_at: 2026-11-05T00:58:12
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-07-godot-card-fan-hand-layout-algorithm]
---

# 卡牌 pivot 设在底边中点的扇形手牌布局数学——pivot_offset/底边坐标/旋转弧线与 HandArea 高度计算

## Scenario
卡牌游戏中手牌呈扇形排列，每张卡牌以底边中点为轴旋转不同角度。在计算卡牌位置、HandArea 容器高度、点击命中区域时，需要正确理解 Godot Control 节点的 `pivot_offset` 与 `position`/`size` 坐标关系。常见错误是把 `position.y` 当作卡牌底部坐标（实际底部是 `position.y + size.y`），或把 HandArea 高度设为卡牌高度（未计入旋转后弧线扫过的额外高度），导致旋转后卡牌顶部溢出或布局错位。

## Key Signals
- 卡牌旋转后顶部溢出 HandArea 容器边界。
- HandArea 高度设为卡牌高度（如 210px），但旋转 15° 后卡牌顶部超出。
- 代码中卡牌底部坐标用了 `position.y` 而非 `position.y + size.y`。
- 扇形手牌中间卡牌（旋转角大）与两侧卡牌（旋转角小）的垂直位置不一致，但计算用的是同一公式。

## Essence
Godot Control 节点的 `position` 是**左上角**坐标，`size` 是宽高。`pivot_offset` 是相对于左上角的旋转/缩放轴心。

当 `pivot_offset = Vector2(size.x / 2, size.y)` 时，旋转轴在**底边中点**：
- 卡牌底边 y 坐标 = `position.y + size.y`（**不是** `position.y`）
- 旋转角度 θ 后，卡牌顶部相对底边的垂直距离 = `size.y * cos(θ)`
- 卡牌顶部相对底边的水平偏移 = `size.y * sin(θ)` × 方向
- HandArea 最小高度需容纳**最大旋转角**时卡牌顶部的弧线扫过位置

关键公式：
```
底边中点 = (position.x + size.x/2, position.y + size.y)
旋转 θ 后顶部 y = 底边y - size.y * cos(θ)
旋转 θ 后顶部 x 偏移 = ±size.y * sin(θ)
```

## Approach
1. **设 pivot 在底边中点**：
   ```gdscript
   card.pivot_offset = Vector2(card.size.x / 2, card.size.y)
   ```

2. **计算卡牌底边坐标**：
   ```gdscript
   var bottom_y = card.position.y + card.size.y  # 不是 position.y
   var bottom_center_x = card.position.x + card.size.x / 2
   ```

3. **计算旋转后包围盒**（推荐，避免手算三角函数）：
   ```gdscript
   var rect = card.get_rect()  # 返回旋转后的 AABB 包围盒
   # 或
   var global_rect = card.get_global_rect()
   ```

4. **HandArea 高度计算**：
   - 最简方案：用 `get_rect()` 取所有卡牌旋转后的最大 y 范围，动态设 HandArea 高度。
   - 手算方案：`HandArea.height = card.size.y * cos(max_angle) + margin`（max_angle 是最大旋转角的绝对值）。

5. **验证**：旋转所有卡牌到最大角度，确认无溢出；点击命中区域正确。

## Faster Next Time
- **用 `get_rect()` 获取旋转后包围盒**而非手算三角函数——Godot 已内置计算，手算容易漏 cos/sin 或搞错方向。
- **设 pivot 时画辅助线**：在 `_draw()` 中画出 pivot 点和底边线，确认旋转轴位置正确。
- **HandArea 高度动态计算**：不要硬编码高度，用卡牌旋转后的实际包围盒动态设置。
- **区分 position 和 pivot**：`position` 是左上角，`pivot_offset` 是相对左上角的轴心偏移，两者坐标系不同。

## Applicability Boundaries
- **适用**：Godot 4 Control 节点；卡牌扇形/扇面手牌布局；pivot 不在中心（在底边、顶边等）的旋转控件布局计算。
- **不适用**：pivot 在中心（`pivot_offset = size / 2`）的对称旋转（旋转后包围盒对称，计算更简单）；非 Godot 引擎（坐标系可能不同）。
- **Godot 版本**：验证于 Godot 4.7.1；`get_rect()` 返回的是局部坐标 AABB，`get_global_rect()` 返回全局坐标。
- **注意**：若卡牌有 `scale` 变换，`size` 不变但实际渲染尺寸 = `size * scale`，需额外计入。

## Evidence or Examples
- 项目 `card`（Godot 4 卡牌游戏）中卡牌 `pivot_offset = Vector2(size.x / 2, size.y)`，扇形手牌旋转角度 ±15°。初始 HandArea 高度设为卡牌高度（210px），旋转后顶部溢出。修正：HandArea 高度改为 `card.size.y * cos(deg_to_rad(15)) + margin ≈ 203 + 10 = 213px`，或用 `get_rect()` 动态计算。卡牌底部坐标用 `position.y + size.y` 而非 `position.y`。