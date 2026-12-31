---
id: 2026-10-08-godot-arrow-rendering-glow-effect
title: Godot 箭头/指示线渲染：发光层 + 主线 + 起点圆圈 + 凹底箭头分层绘制
category: coding-pattern
nature: technique
created_at: 2026-10-08T00:45:58
updated_at: 2026-10-08T01:21:54
tags: [Godot, 箭头渲染, 发光效果, 指示线, 分层绘制]
keywords: [Godot, arrow rendering, glow effect, indicator line, layered drawing, draw_line, draw_circle, draw_polygon, concave arrowhead, origin circle, gold color, _draw, QueueRedraw, 指示箭头, 发光层, 起点圆圈]
problem_patterns: [indicator-line-too-thin-not-visible, arrow-needs-glow-and-layered-visual-hierarchy, arrow-origin-needs-start-marker, draw-callback-layered-rendering-pattern]
source_sessions: [ses_ee8c5256dfferGDIOhZ21ftKdv]
project: card
severity: low
quality_score: 78
hit_count: 2
last_hit_at: 2026-10-29T16:54:29
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-07-card-drag-two-phase-aim-ux-anti-pattern, 2026-10-08-card-unified-drag-target-spring-threshold]
---

# Godot 箭头/指示线渲染：发光层 + 主线 + 起点圆圈 + 凹底箭头分层绘制

## Scenario

卡牌游戏中拖拽瞄准目标时需要绘制箭头指示线（从卡牌指向目标）。简单用 `draw_line` 画一条细线太不明显，缺乏视觉冲击力和方向感。需要一种分层绘制方案：发光底色 + 主线 + 起点圆圈 + 凹底四边形箭头，让箭头醒目且有层次感。

## Key Signals

- 单一 `draw_line` 绘制的箭头太细，在复杂背景中不醒目
- 箭头起点无标记，用户看不出箭头从哪个位置发出
- 箭头头部用简单三角形不够精致，缺乏方向指示感
- 需要发光效果但不想用 Shader（过度复杂）或后处理（性能开销）

## Essence

**在 `_draw()` 中分层绘制四个元素**，从底到顶：

1. **发光层**：用较粗的半透明线（宽度 6-8px，alpha 0.3）画在主线下方，模拟发光光晕
2. **主线**：用较细的不透明线（宽度 2-3px）画实际指示线
3. **起点圆圈**：在箭头起点画一个实心圆（半径 4-5px），标记发出位置
4. **凹底四边形箭头**：箭头头部不用三角形而用凹底四边形（底边向内凹），更有箭头感

颜色用金黄色系（如 `Color(1.0, 0.85, 0.3)`）在大多数背景上醒目。

## Approach

1. **在 `_draw()` 中分层绘制**：
   ```gdscript
   func _draw() -> void:
       if not is_dragging:
           return
       var start = to_local(drag_start_pos)
       var end = to_local(get_global_mouse_position())
       var dir = (end - start).normalized()
       var perp = Vector2(-dir.y, dir.x)

       # 1. 发光层（粗、半透明）
       draw_line(start, end, Color(1.0, 0.85, 0.3, 0.3), 7.0)

       # 2. 主线（细、不透明）
       draw_line(start, end, Color(1.0, 0.85, 0.3), 2.5)

       # 3. 起点圆圈
       draw_circle(start, 5.0, Color(1.0, 0.85, 0.3))

       # 4. 凹底四边形箭头
       var arrow_len = 16.0
       var arrow_w = 10.0
       var tip = end
       var base = end - dir * arrow_len
       var left = base + perp * arrow_w
       var right = base - perp * arrow_w
       var concave = base + dir * arrow_len * 0.3  # 凹底点
       draw_polygon(
           PackedVector2Array([tip, left, concave, right]),
           PackedColorArray([Color(1.0, 0.85, 0.3), Color(1.0, 0.85, 0.3),
                             Color(1.0, 0.85, 0.3), Color(1.0, 0.85, 0.3)])
       )
   ```

2. **拖拽中触发重绘**：
   ```gdscript
   func _process(delta):
       if is_dragging:
           queue_redraw()
   ```

3. **结束拖拽时清除箭头**：
   ```gdscript
   func _on_drag_end():
       is_dragging = false
       queue_redraw()
   ```

## Faster Next Time

- 箭头/指示线用 `_draw()` 分层绘制，不要用多个 Node 拼装（Line2D + Sprite 等），`_draw()` 性能更好且代码集中
- 发光效果用"粗半透明线 + 细不透明线"叠加即可，不需要 Shader 或后处理
- 箭头头部用凹底四边形（4 个顶点）比三角形更有箭头感：`[tip, left, concave, right]`，concave 点向箭头方向凹入
- 起点圆圈很重要：没有它用户看不出箭头从哪发出，半径 4-5px 足够
- 金黄色 `Color(1.0, 0.85, 0.3)` 在深色和浅色背景上都醒目，比纯白/纯红更通用
- 拖拽中 `queue_redraw()` 每帧重绘，结束时设 `is_dragging = false` 再 `queue_redraw()` 清除

## Applicability Boundaries

- **适用**：Godot 4.x 中需要在 `_draw()` 里绘制箭头/指示线/瞄准线的场景
- **适用**：拖拽指示、技能瞄准、路径预览等需要方向指示的 UI
- **不适用**：需要动画箭头（如流动光效沿箭头移动）——需 Shader 或 AnimationPlayer
- **不适用**：3D 场景中的箭头——需用 Mesh 或 ImmediateMesh
- **性能**：`_draw()` 每帧重绘在少量箭头时无性能问题；如需同时绘制大量箭头（>50），考虑批处理或 Line2D
- **颜色**：金黄色适用于大多数游戏背景；若背景偏黄/金，需换对比色

## Evidence or Examples

- 项目 `card`（Godot 4.7 卡牌 Roguelike）的 `card_ui.gd` 中 `_draw()` 实现箭头分层绘制
- 发光层：宽度 7px、alpha 0.3 的半透明线
- 主线：宽度 2.5px 不透明线
- 起点圆圈：半径 5px 实心圆
- 凹底箭头：长 16px、宽 10px、凹底深度 30% 的四边形
- 颜色：`Color(1.0, 0.85, 0.3)` 金黄色