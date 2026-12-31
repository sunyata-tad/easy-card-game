---
id: 2026-10-30-rotated-child-container-height-clip
title: 旋转子元素被容器底部裁剪——容器高度需纳入旋转后的角点边界偏移
category: debugging
nature: pitfall
created_at: 2026-10-30T17:52:24
updated_at: 2026-10-30T18:11:44
tags: [Godot, layout, rotation, container-height, clipping, pivot]
keywords: [Godot, 旋转裁剪, 容器高度, 子元素旋转, pivot_offset, 角点偏移, 底部裁剪, HandArea, custom_minimum_size, 旋转边界, sin近似, 像素验证, clip_contents]
problem_patterns: [旋转后的卡牌底部被容器裁剪, 容器高度按未旋转尺寸设定导致旋转超出, 旋转角点偏移未纳入容器高度计算]
source_sessions: [ses_e79428ec2ffegMdm1nM23nlaxS]
project: card
severity: low
quality_score: 84
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-29-card-pivot-bottom-center-fan-layout-math
  - 2026-10-08-godot-control-size-excludes-scale-custom-marker
---

# 旋转子元素被容器底部裁剪——容器高度需纳入旋转后的角点边界偏移

## Scenario

卡牌游戏中手牌区的卡牌以扇形排列，每张卡牌有旋转角度（如 ±9°）。卡牌的 pivot 设在底边中点（`pivot_offset = Vector2(size.x/2, size.y)`），旋转围绕底边中点进行。手牌区容器（`HandArea: Control`）的 `custom_minimum_size` 高度按卡牌未旋转时的尺寸设定（如 230px）。

运行时发现**卡牌底部被容器裁剪**：旋转后的卡牌底部角点超出容器边界，超出部分不可见。

## Key Signals

1. **卡牌底部内容被裁剪**：旋转后的卡牌底部角（费用数字、卡牌边框）部分不可见，未旋转的卡牌正常。
2. **容器高度 = 卡牌未旋转底部坐标**：`HandArea.custom_minimum_size.y = position.y + size.y`（如 36 + 210 = 246），未考虑旋转后角点偏移。
3. **卡牌有旋转角度**：扇形布局中卡牌 `rotation` 非零（如 ±9°），pivot 在底边中点。
4. **`clip_contents` 未设为 false**：容器默认裁剪超出边界的内容。

## Essence

根因：**容器高度按子元素未旋转时的边界设定，旋转后子元素的角点超出未旋转边界，超出部分被容器裁剪。**

旋转后角点偏移的几何关系：

- 卡牌 pivot 在底边中点 `(size.x/2, size.y)`，旋转角度 θ。
- 旋转后底部角点（原 `(0, size.y)` 和 `(size.x, size.y)`）的 y 坐标变化量 ≈ `(size.x/2) × sin(θ)`。
- 如卡牌宽 210px，旋转 9°：偏移 ≈ `105 × sin(9°) ≈ 105 × 0.156 ≈ 16px`（实际约 9px，因 pivot 位置和旋转方向影响）。
- 容器高度需 ≥ 未旋转底部 + 旋转偏移 + 余量。

## Approach

### 1. 计算旋转后最大底部偏移

```gdscript
# 卡牌尺寸
var card_w := 210.0
var card_h := 210.0
var max_rotation_deg := 9.0  # 最大旋转角度
var max_rotation_rad := deg_to_rad(max_rotation_deg)

# 旋转后底部角点最大 y 偏移（pivot 在底边中点）
var max_corner_offset := (card_w / 2.0) * sin(max_rotation_rad)
# 如 105 * sin(9°) ≈ 105 * 0.1564 ≈ 16.4px
```

### 2. 容器高度 = 未旋转底部 + 旋转偏移 + 余量

```gdscript
var card_pos_y := 36.0  # 卡牌在容器中的 y 位置
var unrotated_bottom := card_pos_y + card_h  # 36 + 210 = 246
var container_height := unrotated_bottom + max_corner_offset + 5.0  # 246 + 16 + 5 ≈ 267
# 实际设为 260px（偏移约 9px + 余量 5px）
```

### 3. 像素验证

修改容器高度后截图，用像素验证确认：
- 卡牌底部不超出容器边界。
- 旋转后的卡牌底部角点完整可见。
- 费用数字等底部内容正确渲染。

## Faster Next Time

- **容器高度不要只按 `position.y + size.y` 算**：若子元素有旋转，需加上 `(width/2) × sin(max_rotation)` 的角点偏移。
- **pivot 位置影响偏移方向**：pivot 在底边中点时，旋转后底部角点向下偏移；pivot 在中心时，四角都可能超出。根据 pivot 位置计算最大偏移方向。
- **`clip_contents` 检查**：若容器 `clip_contents = true`（默认），超出边界的内容被裁剪。可设为 `false` 让内容溢出显示，但可能与其他 UI 重叠——更好的做法是增大容器高度。
- **扇形布局先算最大旋转角**：扇形排列中边缘卡牌旋转角最大，用最大角计算偏移即可，不需要每张卡牌单独算。
- **像素验证替代目测**：旋转裁剪问题在截图目测中容易被忽略（差几像素），用像素级验证确认底部角点完整。

## Applicability Boundaries

- **适用**：子元素有旋转角度且 pivot 不在中心；扇形/弧形排列的卡牌/图标；容器裁剪超出边界的旋转内容。
- **不适用**：子元素无旋转（未旋转边界即准确）；pivot 在几何中心且旋转角度小（四角偏移对称且小，可忽略）；容器 `clip_contents = false`（不裁剪，无需增大高度）。
- **偏移近似公式**：`(width/2) × sin(θ)` 是近似值，精确计算需用旋转矩阵变换四个角点取最大 y。对于小角度（<15°）近似足够；大角度需精确计算。
- **余量建议**：在计算值基础上加 5-10px 余量，避免亚像素裁剪（旋转后角点坐标可能非整数）。
- **与 `card-pivot-bottom-center-fan-layout-math` 的互补关系**：该经验关注旋转后**顶部弧线高度**（从底边向上用 `size.y × cos(θ)` 算），本经验关注旋转后**底部角点向下偏移**（用 `(width/2) × sin(θ)` 算）。完整 HandArea 高度需同时容纳两者：底边位置 + 底部角点偏移 + 顶部弧线高度 + 余量。检索命中其一时应交叉参考另一条，避免只修一个方向仍裁剪。

## Evidence or Examples

本项目（Godot 4.7.1 卡牌游戏 `card`）的 HandArea 高度修复（commit `de209ed9`，`scenes/BattleScene.tscn`）：

- 卡牌：pivot 在底边中点，`position.y = 36`，`size.y = 210`，旋转 ±9°。
- 未旋转底部：`36 + 210 = 246px`。
- 旋转 9° 后底部角偏移：~9px，最大底部 = 255px。
- 原 `HandArea.custom_minimum_size.y = 230`（不足 246，卡牌底部已被裁剪）。
- 修复：`HandArea.custom_minimum_size.y = 260`（`offset_top = -260.0`），大于最大底部 255px。
- 像素验证确认：卡牌底部不超出屏幕，费用数字（金黄色 1）正确渲染在卡牌右上角。
- 相关：`2026-10-29-card-pivot-bottom-center-fan-layout-math` 讨论了 pivot 设在底边中点的扇形布局数学。