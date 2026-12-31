---
id: 2026-10-07-hand-relayout-tween-skip-interacting
title: 手牌重排用 Tween 平滑过渡并跳过交互中的卡牌，避免打出后剩余卡牌瞬移
category: coding-pattern
nature: technique
created_at: 2026-10-07T02:35:00
updated_at: 2026-10-07T02:48:46
tags: [Godot, 卡牌游戏, 手牌重排, Tween, 布局动画, 交互跳过]
keywords: [Godot, hand relayout, hand display update, tween animation, EASE_OUT, skip interacting card, skip hover, skip selected, original scale restore, position tween, layout animation, 手牌重排, 打出卡牌后重排, 瞬移修复]
problem_patterns: [打出卡牌后剩余手牌瞬间跳位无动画, 重排 tween 干扰正在悬停/选中的卡牌, 重排后卡牌 scale 未复位]
source_sessions: [ses_eed8d047bffeQ2Q8AUbI0XvXIw]
project: card
severity: medium
quality_score: 82
utility_score: 75
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-07-card-scale-tier-interaction-feel-tuning, 2026-09-09-card-drag-interaction-state-tracking]
---

# 手牌重排用 Tween 平滑过渡并跳过交互中的卡牌，避免打出后剩余卡牌瞬移

## Scenario

卡牌游戏中，打出一张牌后手牌减少，剩余卡牌需要重新排列居中。初版 `update_hand_display()` 直接对每张卡牌赋值 `card.position = new_pos`，导致所有剩余卡牌瞬间跳到新位置，视觉上像"闪现"而非"滑动"，手感粗糙。更严重的是：如果玩家正悬停在某张卡牌上（已放大），或某张卡牌处于选中状态，重排 tween 会把它的 position 和 scale 强制覆盖，导致悬停放大效果被打断、选中卡牌被拉走，交互状态与布局动画冲突。

## Key Signals

- 打出一张牌后，剩余手牌"瞬移"到新位置，无任何滑动动画
- 鼠标悬停在卡牌上（已放大 1.12x）时打出另一张牌，悬停卡牌的 scale 被重排逻辑强制复位为默认 0.72x，放大效果消失
- 选中一张卡牌后打出另一张牌，选中卡牌的 position 被重排 tween 拉动，视觉跳跃
- 重排后某些卡牌的 `scale` 残留为非默认值（上一次 tween 未完成就被新的覆盖）

## Essence

**重排动画必须用 Tween 平滑过渡 position，不能直接赋值**。但更重要的是：**重排时必须跳过正在交互（悬停/选中/拖拽）的卡牌**，否则布局动画会打断交互状态。跳过的卡牌保持当前 position 和 scale 不变，等交互结束后再单独归位。

同时，重排 tween 启动前要保存每张卡牌的 `original_scale`，tween 完成后恢复，避免 scale 残留。

## Approach

1. `update_hand_display()` 中计算每张卡牌的目标位置后，用 tween 过渡而非直接赋值：
   ```gdscript
   func update_hand_display() -> void:
       var cards = _hand_area.get_children()
       var total = cards.size()
       for i in total:
           var card = cards[i]
           var target_pos = _calc_hand_position(i, total)
           # 跳过交互中的卡牌
           if card._is_hovering or card._is_selected or card._is_dragging:
               continue
           # 用 tween 平滑过渡
           var tween = create_tween()
           tween.tween_property(card, "position", target_pos, 0.18) \
                .set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
   ```

2. 重排时恢复非交互卡牌的 scale 到默认值（用 tween，不要直接赋值）：
   ```gdscript
   if not card._is_hovering and not card._is_selected:
       tween.parallel().tween_property(card, "scale",
           Vector2(SCALE_DEFAULT, SCALE_DEFAULT), 0.18)
   ```

3. 交互结束后（mouse_exited / 选中取消 / 拖拽结束）调用一次 `update_hand_display()` 把跳过的卡牌归位。

4. tween 时长建议 0.15～0.20s，用 `EASE_OUT`（快出慢停）手感最自然；`EASE_IN` 会有迟滞感。

## Faster Next Time

- **第一反应**：任何列表/手牌重排，先问"打出/删除一个元素后剩余元素怎么动"——如果答案是"直接赋值 position"，立刻改成 tween
- 重排 tween 前必查：当前有没有卡牌处于悬停/选中/拖拽状态？有就跳过，不要让布局动画打断交互
- tween 时长 0.18s 是手感甜区：<0.1s 看不出动画，>0.3s 感觉迟钝
- 用 `EASE_OUT` 让卡牌"快滑到位再停住"，比 `EASE_IN`（慢慢启动）手感好
- 重排后检查 scale 是否残留：tween 被 kill 或覆盖时 scale 可能停在中间值，需显式恢复

## Applicability Boundaries

- **适用**：Godot 4.x 中动态列表/手牌区域，元素会被增删并重新排列
- **适用**：元素有独立的交互状态（悬停放大、选中高亮、拖拽），重排不能打断这些状态
- **不适用**：静态布局（元素位置固定不变，无需 tween）
- **不适用**：性能敏感场景中大量元素同时重排（每张卡牌一个 tween 有开销，>50 个元素考虑用 Tween 并行组或直接赋值）
- **边界**：跳过交互卡牌后，该卡牌的 position 会"卡"在旧位置，交互结束后必须补一次重排归位，否则位置永久偏移
- **边界**：`create_tween()` 每次创建新 tween，若高频调用 `update_hand_display()` 会堆积 tween，建议先 kill 旧 tween

## Evidence or Examples

- 项目 `card` 中 `scripts/battle/ui_controller.gd` 的 `update_hand_display()` 初版直接赋值 `card.position`
- 问题表现：打出牌后剩余手牌瞬移、悬停卡牌放大被打断、选中卡牌被拉走
- 修复提交 `240841e4`：加 0.18s `TRANS_SINE + EASE_OUT` tween，跳过 `_is_hovering`/`_is_selected`/`_is_dragging` 的卡牌，补全 `original_scale` 恢复
- 配合 `2026-10-07-card-scale-tier-interaction-feel-tuning` 的缩放分档，重排时恢复非交互卡牌到 `SCALE_DEFAULT = 0.72`