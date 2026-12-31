---
id: 2026-10-07-card-scale-tier-interaction-feel-tuning
title: 卡牌交互缩放分档调优：避免单一大倍数导致遮挡、闪烁与拖拽看不清目标
category: coding-pattern
nature: technique
created_at: 2026-10-07T02:35:00
updated_at: 2026-10-07T02:48:46
tags: [Godot, 卡牌游戏, 鼠标交互, 缩放手感, Tween, 弹性缓动]
keywords: [Godot, card scale, hover scale, press scale, drag scale, select scale, tween, TRANS_BACK, TRANS_ELASTIC, lerp, smooth follow, occlusion, flicker, interaction feel, 手感调优, 缩放分档]
problem_patterns: [悬浮缩放过大导致遮挡相邻卡牌, 悬停闪烁, 拖拽放大看不清目标, 缩放瞬变无缓动手感生硬]
source_sessions: [ses_eed8d047bffeQ2Q8AUbI0XvXIw]
project: card
severity: medium
quality_score: 84
utility_score: 80
hit_count: 1
last_hit_at: 2026-10-29T21:47:14
low_quality_hit_count: 0
tier: A
related_experiences: [2026-09-09-card-drag-interaction-state-tracking, 2026-10-07-hand-zone-drag-scroll-overflow]
---

# 卡牌交互缩放分档调优：避免单一大倍数导致遮挡、闪烁与拖拽看不清目标

## Scenario

卡牌游戏中卡牌需要响应多种鼠标交互：悬浮（预览放大）、按下（确认反馈）、拖拽（瞄准目标）、选中（高亮保持）。初版常把所有交互状态统一设为同一个较大缩放倍数（如 1.55x），导致一系列手感问题：放大后遮挡相邻卡牌看不清、悬浮进出时闪烁、拖拽时卡牌过大挡住目标区域无法瞄准。需要为每种交互状态分别调优缩放倍数并叠加缓动，让手感细腻而非生硬。

## Key Signals

- 悬浮放大 1.55x 后，相邻卡牌被完全遮挡，玩家无法同时看到手牌全貌
- 鼠标在卡牌边缘快速移动时反复触发 mouse_entered/exited，缩放在 1.0↔1.55 间剧烈跳变（闪烁）
- 拖拽模式下卡牌仍 1.55x，挡住战场目标区域，无法看清要打哪个敌人
- 缩放直接赋值 `scale = Vector2(1.55, 1.55)`，无缓动，状态切换瞬间跳变，手感生硬
- 选中状态与悬浮状态用同一倍数，选中后鼠标移开仍 1.55x，视觉混乱

## Essence

**交互缩放必须按状态分档，而非统一一个大倍数**。每种交互状态的视觉目的不同，所需倍数也不同：

| 状态 | 倍数 | 目的 |
|------|------|------|
| 默认 | 0.72 | 缩小以容纳更多手牌 |
| 悬浮 | 1.12 | 轻微放大预览，不遮挡邻居 |
| 按下 | 1.15 | 比悬浮略大，确认反馈 |
| 拖拽 | 1.0 | 恢复原始大小，不挡目标 |
| 选中 | 1.15 | 高亮保持，与按下一致 |

**缩放切换必须叠加缓动**，不能直接赋值。用 `Tween` + `TRANS_BACK`（弹性回弹）或 `TRANS_ELASTIC` 让缩放有"弹"的质感。对于鼠标跟随的连续缩放（如悬浮跟随鼠标位置），用 `lerp` 平滑插值而非直接赋值，避免抖动。

## Approach

1. 为每种交互状态定义独立缩放常量：
   ```gdscript
   const SCALE_DEFAULT := 0.72
   const SCALE_HOVER := 1.12
   const SCALE_PRESS := 1.15
   const SCALE_DRAG := 1.0
   const SCALE_SELECT := 1.15
   ```

2. 状态切换时用 Tween + 弹性缓动过渡，不要直接赋值：
   ```gdscript
   func _tween_scale(target: float, duration: float = 0.12) -> void:
       var tween = create_tween()
       tween.tween_property(self, "scale", Vector2(target, target), duration) \
            .set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
   ```

3. 悬浮跟随鼠标位置时用 lerp 平滑插值，每帧逼近目标而非跳变：
   ```gdscript
   func _process(delta: float) -> void:
       if _is_hovering:
           position = position.lerp(_target_pos, 1 - exp(-15 * delta))
   ```
   （用 `1 - exp(-k * delta)` 做帧率无关的指数衰减，比 `lerp(a, b, 0.2)` 更稳定）

4. 拖拽模式下恢复 `SCALE_DRAG = 1.0`，让卡牌不遮挡目标区域：
   ```gdscript
   if _is_dragging:
       _tween_scale(SCALE_DRAG)
   ```

5. 选中状态优先级高于悬浮：选中后即使鼠标移开仍保持 `SCALE_SELECT`，不回落到默认。

## Faster Next Time

- **第一反应**：任何 UI 元素需要多种交互缩放时，先画状态→倍数映射表，不要用一个 magic number 打天下
- 悬浮倍数经验值：默认的 1.1～1.2 倍足够预览，超过 1.3 就开始遮挡邻居
- 拖拽倍数应 ≤ 1.0（恢复原始或更小），因为拖拽目的是瞄准目标，放大反而碍事
- 缓动首选 `TRANS_BACK + EASE_OUT`，有轻微回弹手感好；`TRANS_ELASTIC` 弹得太多容易晕
- 鼠标跟随用 `lerp` + 指数衰减（`1 - exp(-k*delta)`），比固定系数 lerp 帧率更稳定
- 闪烁问题先检查是否 mouse_entered/exited 在边缘反复触发，加 `_is_hovering` 去重或扩大判定区域

## Applicability Boundaries

- **适用**：Godot 4.x 中需要多种鼠标交互状态的 UI 元素（卡牌、棋子、图标、列表项）
- **适用**：手牌区卡牌密集、相邻卡牌间距小于单卡宽度的场景
- **不适用**：单一交互状态的简单按钮（直接用 Control 的内置 pressed/hover 主题即可）
- **不适用**：3D 场景中的物体缩放（3D 用 SpatialTween，坐标体系不同）
- **边界**：`TRANS_BACK` 的回弹量由 `t` 决定，若 duration 过短（<0.05s）回弹不可见，建议 duration ≥ 0.1s
- **边界**：lerp 衰减系数 k 建议 10～20，过小跟随迟钝，过大等于没缓动

## Evidence or Examples

- 项目 `card`（Godot 4.x 卡牌 Roguelike）中 `scripts/ui/card_ui.gd` 初版悬浮/按下/拖拽统一 1.55x
- 问题表现：悬浮时遮挡相邻卡牌、拖拽时挡住敌人区域无法瞄准、边缘移动闪烁
- 修复提交 `fcdebf0e`：改为悬浮 1.12 / 按下 1.15 / 拖拽 1.0 / 选中 1.15，叠加 `TRANS_BACK` 缓动 + lerp 平滑跟随
- 同时配合默认缩小至 0.72x（提交 `e7e6099b`），悬停放大至 1.0x 可看清卡牌描述
- 相关经验 `2026-09-09-card-drag-interaction-state-tracking` 记录了跨实例互斥状态追踪的静态变量模式，本经验补充其缩放倍数调优部分