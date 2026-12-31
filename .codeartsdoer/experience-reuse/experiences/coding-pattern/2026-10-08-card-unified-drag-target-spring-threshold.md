---
id: 2026-10-08-card-unified-drag-target-spring-threshold
title: 卡牌拖拽选目标统一方案：小范围弹簧跟随 + 拖拽距离阈值触发选中 + 释放判定
category: coding-pattern
nature: technique
created_at: 2026-10-08T00:45:58
updated_at: 2026-10-08T01:21:54
tags: [card-game, drag-to-target, unified-drag, spring-follow, threshold-select, Godot]
keywords: [card game, drag to target, unified drag, spring follow, mouse offset, threshold trigger, select state, distance threshold, hand area boundary, target selection, release判定, 弹簧拖动, 阈值选中, Godot, Area2D]
problem_patterns: [unified-single-phase-drag-follow-and-aim, spring-follow-with-damping-coefficient, distance-threshold-triggers-select-state, release-on-target-judges-play-or-cancel]
source_sessions: [ses_ee8c5256dfferGDIOhZ21ftKdv]
project: card
severity: medium
quality_score: 75
hit_count: 2
last_hit_at: 2026-10-08T03:39:26
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-07-card-drag-two-phase-aim-ux-anti-pattern, 2026-09-09-card-drag-interaction-state-tracking, 2026-10-07-card-scale-tier-interaction-feel-tuning]
---

# 卡牌拖拽选目标统一方案：小范围弹簧跟随 + 拖拽距离阈值触发选中 + 释放判定

## Scenario

卡牌游戏中攻击牌需拖拽指定目标。此前的两阶段设计（拖出手牌区→卡牌飞回原位→箭头瞄准→释放）已被诊断为 UX 反模式（参见 `2026-10-07-card-drag-two-phase-aim-ux-anti-pattern`）。本经验记录落地实施的统一单阶段方案：卡牌始终跟随鼠标（弹簧式），拖拽距离超过阈值时进入"选中"状态（放大+摆正+上移），释放时判定是否在目标上。

## Key Signals

- 两阶段方案用户反馈"拖动不舒服""拖动区域太少"（详见反模式经验）
- 需要一种让卡牌始终跟随鼠标、拖到目标上释放即打出的交互
- 手牌区边界判定不够直观，需改用拖拽距离阈值
- 选中状态需有明确视觉反馈（放大、摆正、上移），让用户知道"可以释放了"

## Essence

**统一单阶段拖拽方案的三要素**：

1. **弹簧式跟随**：卡牌位置 = 鼠标位置 × 0.3（或用 lerp 平滑跟随），卡牌在小范围内跟随鼠标但不完全重叠，保持视觉关联感的同时不遮挡目标区域。系数 0.3 使卡牌移动量是鼠标的 30%，既跟随又有"弹性"感。

2. **距离阈值触发选中**：当鼠标拖拽距离超过阈值（如 60px）时，卡牌进入"选中"状态——放大（如 scale 1.15）、摆正（rotation 归零）、上移（y 偏移），视觉上"准备好释放"。这替代了"拖出手牌区边界"的判定，用距离阈值更直观。

3. **释放判定**：鼠标释放时检测是否在目标 Area2D 上——在目标上则打出，不在则取消拖拽回手牌原位。

## Approach

1. **拖拽中弹簧跟随**：
   ```gdscript
   # _input 或 _process 中，drag 状态下：
   var target_pos = get_global_mouse_position() * 0.3 + original_position * 0.7
   global_position = global_position.lerp(target_pos, 0.3)
   ```
   或更简单的直接跟随（系数可调）：
   ```gdscript
   global_position = original_position + (get_global_mouse_position() - drag_start_pos) * 0.3
   ```

2. **距离阈值触发选中状态**：
   ```gdscript
   var drag_distance = (get_global_mouse_position() - drag_start_pos).length()
   if drag_distance > 60.0 and not is_selected:
       is_selected = true
       # 选中视觉反馈：放大 + 摆正 + 上移
       var tween = create_tween()
       tween.tween_property(self, "scale", Vector2(1.15, 1.15), 0.1)
       tween.parallel().tween_property(self, "rotation", 0.0, 0.1)
   elif drag_distance <= 60.0 and is_selected:
       is_selected = false
       # 回到拖拽态视觉
   ```

3. **释放时判定目标**：
   ```gdscript
   # _input 中，drag 状态下释放：
   if event is InputEventMouseButton and not event.pressed:
       var targets = get_tree().get_nodes_in_group("enemies")
       for target in targets:
           if target.get_global_rect().has_point(get_global_mouse_position()):
               play_card_on_target(target)
               return
       # 未命中任何目标，取消拖拽
       cancel_drag()
   ```

4. **拖拽中高亮悬停目标**（辅助反馈）：
   ```gdscript
   # 用 Area2D.mouse_entered/exited 在拖拽过程中高亮潜在目标
   # 或在 _process 中实时检测鼠标是否在目标 rect 内
   ```

## Faster Next Time

- 实现拖拽选目标交互时，第一选择是"卡牌始终跟随鼠标"而非"拖出区域后切换模式"
- 弹簧系数 0.3 是经验值：太小（<0.1）卡牌几乎不动失去跟随感，太大（>0.5）卡牌遮挡目标
- 距离阈值 60px 适用于手牌区到底部目标区距离约 200px 的布局；布局不同需重新标定
- 选中状态的视觉反馈（放大+摆正+上移）要同时叠加，单一反馈不够明显
- 释放判定用 `get_global_rect().has_point()` 检测鼠标在目标上，比 Area2D 信号更可控（拖拽中 Area2D 信号可能不触发）
- 先实现"跟随+释放判定"核心逻辑，再叠加选中状态视觉反馈，分步验证

## Applicability Boundaries

- **适用**：卡牌/棋子/物品拖拽到目标身上释放的交互（需指定目标的操作）
- **适用**：Godot 4.x，鼠标交互场景（PC 端）
- **不适用**：触屏拖拽——无 hover 状态，弹簧跟随系数和阈值需重新调优
- **不适用**：无需指定目标的拖拽（拖到任意位置即打出）
- **参数依赖**：弹簧系数 0.3 和距离阈值 60px 针对具体布局标定，不同分辨率/布局需重新调整
- **关联**：本经验是 `2026-10-07-card-drag-two-phase-aim-ux-anti-pattern`（反模式诊断，nature: decision）的**落地实现方案**（nature: technique）。该反模式经验回答"为什么两阶段不好"，本经验回答"怎么做到统一单阶段"。设计决策阶段先命中反模式经验，实现阶段先命中本经验。

## Evidence or Examples

- 项目 `card`（Godot 4.7 卡牌 Roguelike）的 `card_ui.gd` 中实现统一拖拽方案
- 弹簧跟随系数 0.3：卡牌移动量为鼠标移动量的 30%，保持视觉关联但不遮挡
- 距离阈值 60px：从拖拽起点计算距离，超过 60px 进入选中状态
- 选中状态视觉：scale 1.15 + rotation 归零 + y 上移，三重反馈叠加
- 布局参考：EnemyArea 上方 (y<200)，HandArea 右下 (x:192-1152, y:320-516)，拖拽距离约 120-200px