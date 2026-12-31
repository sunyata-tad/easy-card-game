---
id: 2026-10-16-card-play-discard-trajectory-animation
title: 卡牌打出与弃牌动画轨迹：弧线飞向中央 + 小卡牌占位图沿抛物线飞向弃牌堆
category: coding-pattern
nature: technique
created_at: 2026-10-16T18:58:56
updated_at: 2026-10-16T18:58:56
tags: [Godot, 卡牌游戏, 动画轨迹, 抛物线, 弧线, Tween, 弃牌动画]
keywords: [Godot, card animation, arc trajectory, parabola trajectory, mini card placeholder, fly to center, fly to discard, tween, bezier, parametric curve, discard pile, play card animation, 弧线动画, 抛物线动画, 小卡牌占位图, 弃牌飞行动画]
problem_patterns: [卡牌打出动画直线移动缺乏手感, 弃牌动画移动大卡牌导致原位空缺视觉跳跃, 弃牌飞向弃牌堆动画与手牌重排时序冲突]
source_sessions: [ses_f3d554e82ffeeYrSTF0axxkSN8]
project: card
severity: medium
quality_score: 82
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-07-godot-play-card-animation-timeline-hand-relayout, 2026-10-07-card-scale-tier-interaction-feel-tuning]
---

# 卡牌打出与弃牌动画轨迹：弧线飞向中央 + 小卡牌占位图沿抛物线飞向弃牌堆

## Scenario

卡牌游戏中打出一张牌需要两段飞行动画：从手牌位置飞向屏幕中央展示效果，再飞向弃牌堆消散。简单的直线 tween 移动缺乏手感，视觉上像"滑行"而非"打出"。此外，直接移动大卡牌节点飞向弃牌堆存在两个问题：① 大卡牌飞行时手牌区原位突然空缺，视觉跳跃；② 大卡牌飞行路径与剩余手牌重排动画可能重叠干扰。需要用弧线轨迹增强打出手感，并用小卡牌占位图沿抛物线飞向弃牌堆来解耦弃牌动画与手牌区布局。

## Key Signals

- 卡牌打出动画用直线 tween（`tween_property(position, start, end)`），视觉上像滑行，缺乏"打出"的弧线手感
- 弃牌动画直接移动大卡牌节点（如 200×300）飞向弃牌堆，飞行期间手牌区原位空缺明显
- 大卡牌飞行路径与剩余手牌重排 tween 在时间和空间上重叠，视觉混乱
- 弃牌堆区域较小，大卡牌飞到弃牌堆时缩放突变（从 1.0 突变到 0.3），不自然

## Essence

**打出动画用弧线轨迹，弃牌动画用小卡牌占位图 + 抛物线轨迹**。两者解决不同问题：

1. **弧线打出**：卡牌从手牌位置飞向屏幕中央时，叠加一个垂直方向的弧线偏移，让卡牌"划过弧线"而非直线滑行。弧线用参数方程在 tween 的进度上叠加偏移：`y_offset = sin(progress * PI) * arc_height`，`progress` 从 0 到 1，弧线高度 `arc_height` 控制弧度。

2. **小卡牌占位图弃牌**：不移动大卡牌节点本身，而是生成一张小尺寸占位图（如 50×65 像素），用这张小图沿抛物线飞向弃牌堆。大卡牌节点在原位淡出消失。这样：
   - 小图飞行不遮挡手牌区，视觉干净
   - 大卡牌原位淡出，手牌重排同时进行，无空缺跳跃
   - 抛物线轨迹（先升后降）比直线更有"弃出"的抛掷感
   - 小图尺寸固定，不需要缩放动画，避免缩放突变

**抛物线参数方程**：给定起点 `(x0, y0)` 和终点 `(x1, y1)`，抛物线高度 `h`：
```
t ∈ [0, 1]
x = lerp(x0, x1, t)
y = lerp(y0, y1, t) - sin(t * PI) * h   # sin 半波模拟抛物线，h > 0 向上拱
```
用 `sin(t * PI)` 而非真实二次多项式，因为 sin 半波天然起止为 0、中间最大，无需额外边界处理。

## Approach

1. **弧线打出动画**（卡牌飞向屏幕中央）：
   ```gdscript
   func fly_to_center_arc(center_pos: Vector2, duration: float = 0.3, arc_height: float = 80.0):
       var start_pos = global_position
       var tween = create_tween()
       var t: float = 0.0
       tween.tween_method(
           func(progress: float):
               t = progress
               global_position = start_pos.lerp(center_pos, t)
               # 叠加垂直弧线偏移
               global_position.y -= sin(t * PI) * arc_height
           , 0.0, 1.0, duration
       ).set_trans(Tween.TRANS_LINEAR).set_ease(Tween.EASE_IN_OUT)
       await tween.finished
   ```
   - `arc_height` 正值向上拱，负值向下拱；手牌在底部飞向中央通常用正值
   - duration 0.3s 配合 arc_height 80px 视觉自然；过短弧线不可见，过长显得拖沓

2. **小卡牌占位图 + 抛物线弃牌动画**：
   ```gdscript
   func fly_to_discard_parabola(discard_pos: Vector2, duration: float = 0.4, arc_height: float = 60.0):
       # 1. 生成小占位图（从大卡牌截取或用预渲染纹理）
       var mini_tex = _capture_mini_texture(self, Vector2(50, 65))
       var mini_sprite = Sprite2D.new()
       mini_sprite.texture = mini_tex
       mini_sprite.global_position = global_position
       get_tree().current_scene.add_child(mini_sprite)

       # 2. 大卡牌原位淡出
       var fade_tween = create_tween()
       fade_tween.tween_property(self, "modulate:a", 0.0, 0.15)

       # 3. 小占位图沿抛物线飞向弃牌堆
       var start_pos = global_position
       var fly_tween = create_tween()
       fly_tween.tween_method(
           func(t: float):
               mini_sprite.global_position.x = lerpf(start_pos.x, discard_pos.x, t)
               mini_sprite.global_position.y = lerpf(start_pos.y, discard_pos.y, t) - sin(t * PI) * arc_height
               mini_sprite.modulate.a = 1.0 - t  # 同步淡出
           , 0.0, 1.0, duration
       )
       await fly_tween.finished
       mini_sprite.queue_free()
       queue_free()  # 大卡牌节点回收
   ```

3. **小占位图生成方式**（按可用性排序）：
   - **方式 A**：预渲染卡牌正面到 `Image`，缩放为 50×65，转为 `Texture2D`
   - **方式 B**：用 `SubViewport` 截取卡牌 UI 节点渲染结果
   - **方式 C**：若卡牌已有 `texture` 属性（如 TextureRect），直接用该纹理 + 缩放

## Faster Next Time

- **第一反应**：卡牌打出动画"像滑行"时，在直线 tween 上叠加 `sin(t * PI) * arc_height` 垂直偏移即可——不需要贝塞尔曲线或物理引擎
- **弃牌动画不要移动大卡牌节点**：生成小占位图（50×65）飞向弃牌堆，大卡牌原位淡出。这解耦了弃牌飞行与手牌重排，两者可并行无冲突
- **抛物线用 `sin(t * PI)` 半波**而非二次多项式：sin 半波天然起止为 0、中间最大，无需边界条件处理，代码更简洁
- **弧线高度经验值**：打出弧线 `arc_height = 60~100px`，弃牌抛物线 `arc_height = 40~80px`，具体取决于屏幕尺寸和卡牌大小
- **小占位图同步淡出**：飞行过程中 `modulate.a = 1.0 - t`，到弃牌堆时刚好透明，避免突兀消失
- **duration 经验值**：打出弧线 0.3s，弃牌抛物线 0.4s——弃牌稍慢让玩家看清卡牌去向
- **与手牌重排并行**：小占位图飞向弃牌堆的同时，大卡牌原位淡出 + 手牌重排 tween 可同时进行，三者操作不同节点无冲突

## Applicability Boundaries

- **适用**：Godot 4.x 卡牌/棋盘游戏中卡牌打出/弃出/回收需要飞行动画
- **适用**：手牌区卡牌密集，大卡牌飞行会遮挡或干扰手牌重排的场景
- **不适用**：无打出动画的即时出牌（直接消失即可）
- **不适用**：3D 场景中的卡牌飞行（需用 SpatialTween + 3D 曲线）
- **不适用**：卡牌飞行路径无视觉意义（如抽牌从牌堆到手牌，直线即可）
- **边界**：`tween_method` 在 Godot 4.x 中可用；若用 Godot 3.x 需用 `_process` 手动插值
- **边界**：小占位图生成方式取决于卡牌 UI 结构——TextureRect 用方式 C，自定义 _draw 用方式 B，有预渲染纹理用方式 A
- **边界**：`sin(t * PI)` 模拟的抛物线是对称的（上升=下降时间）；若需要不对称轨迹（如先快后慢），用 `sin(t * PI * power)` 调整 `power` 或改用贝塞尔曲线
- **与 `2026-10-07-godot-play-card-animation-timeline-hand-relayout` 的关系**：该经验覆盖打出动画的时序架构（detach → fly_to_center → play_card → fly_to_discard），本经验补充其中 `fly_to_center` 和 `fly_to_discard` 的具体轨迹动画技术

## Evidence or Examples

项目 `card`（Godot 4.x 卡牌 Roguelike）本地证据（session `ses_f3d554e82ffeeYrSTF0axxkSN8`）：

- 打出动画从手牌飞向屏幕中央，叠加弧线轨迹增强手感
- 弃牌动画生成 50×65 小卡牌占位图，沿抛物线飞向弃牌堆区域
- 大卡牌节点在原位淡出消失，小占位图同步淡出
- 弃牌抛物线与手牌重排 tween 并行执行，无视觉冲突
- 弧线高度约 80px，抛物线高度约 60px，屏幕分辨率 1920×1080
- 打出 duration 0.3s，弃牌 duration 0.4s
- 相关经验 `2026-10-07-godot-play-card-animation-timeline-hand-relayout` 记录了打出动画的 detach/reattach 时序架构，本经验补充其轨迹动画实现细节