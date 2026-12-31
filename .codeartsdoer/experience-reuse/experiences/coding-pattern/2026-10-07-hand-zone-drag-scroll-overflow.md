---
id: 2026-10-07-hand-zone-drag-scroll-overflow
title: 手牌超过可见上限时用拖动滚动浏览：默认缩小+悬停放大+区域拖拽平移
category: coding-pattern
nature: technique
created_at: 2026-10-07T02:35:00
updated_at: 2026-10-07T02:48:46
tags: [Godot, 卡牌游戏, 手牌溢出, 拖动滚动, 缩小默认, 悬停放大]
keywords: [Godot, hand overflow, drag scroll, hand zone, card width, max visible, default scale, hover scale, scroll offset, hand drag, 手牌区滚动, 手牌过多, 缩小卡牌, 悬停放大看清描述]
problem_patterns: [手牌数量超过屏幕宽度无法全部显示, 卡牌默认太大放不下, 想看清卡牌描述但卡牌太小]
source_sessions: [ses_eed8d047bffeQ2Q8AUbI0XvXIw]
project: card
severity: low
quality_score: 82
utility_score: 80
hit_count: 3
last_hit_at: 2026-10-16T22:07:12
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-07-card-scale-tier-interaction-feel-tuning, 2026-10-07-hand-relayout-tween-skip-interacting, 2026-10-07-gdscript-type-inference-failure-explicit-type]
---

# 手牌超过可见上限时用拖动滚动浏览：默认缩小+悬停放大+区域拖拽平移

## Scenario

卡牌 Roguelike 中手牌可能累积到 10～20 张。屏幕宽度有限，若卡牌按原始尺寸（如 200×280）排列，超过 5～6 张就放不下。需要一种策略：默认缩小卡牌以容纳更多手牌，悬停时放大看清描述，手牌超过可见上限时允许在手牌区域拖动滚动浏览。

## Key Signals

- 手牌 8 张以上时卡牌超出屏幕宽度，右侧卡牌被裁剪不可见
- 缩小卡牌后（如 0.5x）虽然能放下，但卡牌描述文字太小无法阅读
- 需要同时满足"放得下"和"看得清"两个矛盾需求

## Essence

**三层策略组合解决"放得下"与"看得清"的矛盾**：

1. **默认缩小**：卡牌默认 scale 设为约 0.72（原始 100×140 → 显示约 72×100），单卡宽度 `CARD_WIDTH = 100`，可见上限 `MAX_VISIBLE = 12`，12 张以内不滚动。
2. **悬停放大**：鼠标悬停时 tween 放大至 1.0x（原始尺寸），看清描述文字；移开缩回 0.72x。放大用 `TRANS_BACK + EASE_OUT` 有弹性手感。
3. **拖动滚动**：手牌数 > `MAX_VISIBLE` 时，在手牌区域按住左键拖动，平移整组卡牌的 x 偏移，实现横向滚动浏览。记录拖拽起始 x，按 `event.global_position.x - _drag_last_x` 计算增量，更新 `_hand_scroll_offset`。

## Approach

1. 定义布局常量：
   ```gdscript
   const CARD_WIDTH := 100        # 单卡宽度（含间距）
   const MAX_VISIBLE := 12        # 不滚动的上限
   const SCALE_DEFAULT := 0.72    # 默认缩小
   const SCALE_HOVER := 1.0       # 悬停放大到原始尺寸
   ```

2. `update_hand_display()` 中根据手牌数决定是否启用滚动：
   ```gdscript
   var total = cards.size()
   var scrollable = total > MAX_VISIBLE
   for i in total:
       var card = cards[i]
       var base_x = _calc_hand_position(i, total)
       if scrollable:
           base_x += _hand_scroll_offset
       card.position.x = base_x
   ```

3. 手牌区域 `_gui_input` 中处理拖动滚动：
   ```gdscript
   if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
       if event.pressed:
           _is_hand_dragging = true
           _hand_drag_last_x = event.global_position.x
       else:
           _is_hand_dragging = false
   elif event is InputEventMouseMotion and _is_hand_dragging:
       var dx: float = event.global_position.x - _hand_drag_last_x
       _hand_scroll_offset += dx
       _hand_drag_last_x = event.global_position.x
       _clamp_scroll_offset()
       update_hand_display()
   ```

4. 滚动偏移限幅，防止拖过头：
   ```gdscript
   func _clamp_scroll_offset() -> void:
       var max_scroll = (_hand_area.get_children().size() - MAX_VISIBLE) * CARD_WIDTH
       _hand_scroll_offset = clampf(_hand_scroll_offset, -max_scroll, 0.0)
   ```

## Faster Next Time

- **第一反应**：手牌放不下时先尝试缩小默认 scale，而不是扩大屏幕或减少手牌上限
- 悬停放大到 1.0x（原始尺寸）即可看清描述，不需要放大到 1.5x 以上
- `MAX_VISIBLE` 设为屏幕宽度 / `CARD_WIDTH` 向下取整，留 1～2 张余量
- 拖动滚动的 dx 计算注意类型标注（`var dx: float = ...`），GDScript `:=` 在某些上下文会推断失败
- 滚动偏移必须限幅，否则拖过头卡牌消失到屏幕外

## Applicability Boundaries

- **适用**：Godot 4.x 卡牌/策略游戏中手牌数量可能超过屏幕宽度的场景
- **适用**：卡牌有描述文字需要悬停阅读的需求
- **不适用**：手牌数量固定较少（≤6 张）的游戏，直接原始尺寸排列即可
- **不适用**：移动端（无鼠标悬停），需改为长按放大或双指缩放
- **边界**：缩小后卡牌描述文字若仍太小不可读，需配合悬停放大或单独的详情弹窗
- **边界**：拖动滚动与卡牌自身的拖拽打出可能冲突，需用 `_is_hand_dragging` 和 `_is_dragging`（卡牌级）区分，或用不同鼠标按键
- **边界（与 `card-scale-tier-interaction-feel-tuning` 的悬浮倍数差异）**：本经验的 `SCALE_HOVER = 1.0` 是"溢出缩小到 0.72x 后悬停恢复原始尺寸看清描述"的场景；而 `card-scale-tier` 的 `SCALE_HOVER = 1.12` 是"未溢出时悬停略微放大预览不遮挡邻居"的场景。两者不冲突，是不同场景下的不同选择：溢出时优先"看清"（放大到 1.0 原始），未溢出时优先"不遮挡"（放大到 1.12 略增）。

## Evidence or Examples

- 项目 `card` 中 `scripts/ui/card_ui.gd` + `scripts/ui/hand_layout_presets.gd` 实现该策略
- 提交 `e7e6099b`：默认 scale 0.72，悬停放大至 1.0，`CARD_WIDTH=100`，`MAX_VISIBLE=12`
- 手牌超过 12 张时在手牌区按住左键拖动，按 x 增量更新 `_hand_scroll_offset` 平移整组卡牌
- 配合 `2026-10-07-card-scale-tier-interaction-feel-tuning` 的交互缩放分档，悬停用 `TRANS_BACK + EASE_OUT` 缓动