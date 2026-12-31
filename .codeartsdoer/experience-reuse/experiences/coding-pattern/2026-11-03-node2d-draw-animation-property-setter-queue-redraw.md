---
id: 2026-11-03-node2d-draw-animation-property-setter-queue-redraw
title: Node2D _draw 动画用 Tween 改属性不会自动重绘——须 property setter 调 queue_redraw() 才刷新画面
category: coding-pattern
nature: pitfall
created_at: 2026-11-03T13:45:11
updated_at: 2026-11-03T13:45:11
tags: [godot, Node2D, _draw, queue_redraw, tween, animation, property-setter, custom-rendering]
keywords: [godot, Node2D, _draw, queue_redraw, tween, property-setter, draw-arc, draw-circle, custom-rendering, animation-not-updating, static-frame, radius, alpha, BlockRing, 冲击波, 扩散环, 不重绘, 画面不更新, 属性变化不刷新]
problem_patterns: [tween-modifies-node2d-property-but-draw-not-rerun, _draw-runs-once-then-freezes, custom-shape-animation-static, missing-queue-redraw-on-property-change]
source_sessions: [ses_e60194a3cffeybO1r6XjT0hf57]
project: card
severity: medium
quality_score: 84
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-08-godot-arrow-rendering-glow-effect
  - 2026-11-01-drag-arrow-color-modulate-and-lifecycle
  - 2026-11-03-floating-feedback-parent-free-destroys-child
---

# Node2D _draw 动画用 Tween 改属性不会自动重绘——须 property setter 调 queue_redraw() 才刷新画面

## Scenario

在 Godot 中用 `Node2D._draw()` 自定义绘制动画图形（冲击波环、扩散圈、动态形状、自定义进度条、血条特效等）时，常见模式是：`_draw()` 内用 `draw_arc` / `draw_circle` / `draw_rect` 等按当前属性（如 `radius`、`alpha`、`progress`）绘制，再用 `Tween` 驱动这些属性随时间变化，期望画面随属性变化平滑刷新。

**陷阱**：Tween 确实改了属性值，但 `_draw()` **不会自动重新执行**——画面停留在首次绘制的那一帧，动画"不动"。Node2D 的 `_draw()` 只在节点被标记为"需要重绘"（`queue_redraw()` 被调用）时才重新执行，普通属性变更不会触发重绘标记。这与 Control 节点不同——Control 的部分属性（如 `position`/`size`）变化会自动触发重绘，但 Node2D 的自定义绘制属性没有这个机制。

典型触发条件：实现一个用 `_draw` 画的扩散动画（如受击冲击波环、技能特效圈），用 Tween 驱动 radius/alpha，运行后发现动画不播放、画面静止在初始帧。

## Key Signals

1. **动画静止在首帧**：`_draw()` 内 `print` 确认只执行了一次（或极少次），但 Tween 的 `tween_property` 确实在跑（print 属性值在变）。
2. **属性值在变但画面不变**：在 `_draw()` 里 print `radius`/`alpha` 发现值是初始值（因为 _draw 没被重新调用），而在 `_process` 里 print 同一属性发现值在变——说明属性更新了但没触发重绘。
3. **首次绘制正确**：`_draw()` 首次执行时画面是对的（形状/颜色/位置正确），只是之后不更新。
4. **无报错**：Tween 改属性、`_draw` 不重绘都是 Godot 正常行为，不产生任何错误或警告。

**误导线索**：会怀疑"Tween 没启动""Tween 的 target 对象错了""属性路径写错了"——检查发现 Tween 都正常，但画面就是不动。根因是 `_draw` 的重绘机制，而非 Tween。

## Essence

**Godot 的 `_draw()` 是按需重绘的，不是每帧重绘**。Node2D（及 Control）的 `_draw()` 只在以下情况执行：

1. 节点首次进入场景树并需要绘制时。
2. `queue_redraw()` 被调用后（在下一帧的绘制阶段）。
3. 某些引擎内部触发的重绘（如节点 visible 变化、特定属性变化）。

**普通自定义属性（如 `var radius: float`）的变化不会触发 `queue_redraw()`**。Tween 通过 `tween_property(node, "radius", ...)` 直接设置属性值，但不调用 `queue_redraw()`——所以属性变了，`_draw()` 不知道要重新执行，画面停留在上次绘制的结果。

关键约束：**任何被 `_draw()` 读取的自定义属性，其变化都必须显式触发 `queue_redraw()` 才能让画面更新**。标准做法是用 property setter：在属性的 `set` 方法里改值后调 `queue_redraw()`，这样无论谁改属性（Tween、代码、信号回调）都会触发重绘。

**与 Control 的区别**：Control 节点的 `position`/`size`/`rect_min_size` 等内置属性变化会自动触发重绘（引擎内部处理）；Node2D 的 `position`/`rotation`/`scale` 等变换属性变化也会自动触发重绘。但**自定义属性**（非内置属性）在两者上都不会自动触发重绘——都需要 property setter + `queue_redraw()`。

## Approach

### 1. 诊断（看到"_draw 动画不动"）

```
1. 在 _draw() 开头 print("draw called, radius=", radius) → 确认 _draw 调用次数
   → 若只打印一次，说明 _draw 没被重新调用
2. 在 _process(delta) 里 print(radius) → 确认属性值是否在变
   → 若值在变但 _draw 不重新调用 → 确认根因：属性变化未触发 queue_redraw
3. 检查属性是否有 setter 调 queue_redraw → 若无 → 缺失
```

### 2. 修复：property setter 调 queue_redraw()

```gdscript
# ❌ 普通属性，Tween 改了不会重绘
var radius: float = 10.0
var alpha: float = 1.0

func _draw():
    draw_arc(Vector2.ZERO, radius, 0, TAU, 32, Color(0.45, 0.75, 1.0, alpha), 2.0)

# Tween 驱动
var tween = create_tween()
tween.tween_property(self, "radius", 40.0, 0.3)  # 属性变了但 _draw 不重绘
tween.parallel().tween_property(self, "alpha", 0.0, 0.3)
# 结果：画面静止在 radius=10, alpha=1 的首帧
```

```gdscript
# ✅ property setter 调 queue_redraw()
var radius: float = 10.0:
    set(v):
        radius = v
        queue_redraw()  # 属性变化时标记需要重绘

var alpha: float = 1.0:
    set(v):
        alpha = v
        queue_redraw()

func _draw():
    draw_arc(Vector2.ZERO, radius, 0, TAU, 32, Color(0.45, 0.75, 1.0, alpha), 2.0)

# Tween 驱动（代码不变）
var tween = create_tween()
tween.tween_property(self, "radius", 40.0, 0.3)  # setter 触发 queue_redraw → _draw 重新执行
tween.parallel().tween_property(self, "alpha", 0.0, 0.3)
# 结果：每帧 radius/alpha 变化都触发重绘，动画平滑播放
```

### 3. 替代方案：在 _process 里手动 queue_redraw

若属性较多不想每个都加 setter，可在 `_process` 里无条件调 `queue_redraw()`（每帧重绘）：

```gdscript
func _process(_delta):
    queue_redraw()  # 每帧重绘，简单但开销略大
```

适用场景：动画期间属性频繁变化、setter 方案不便于统一管理。缺点是即使画面没变也每帧重绘，有少量开销；动画结束后应停止 `_process`（`set_process(false)`）或销毁节点。

### 4. 验证

```
1. _draw() 的 print 确认每帧（或每次属性变化）都被重新调用
2. 动画视觉上平滑变化（radius 扩散、alpha 淡出）
3. 动画结束后节点被 queue_free 释放，无残留
```

## Faster Next Time

- **看到 `_draw` + Tween 驱动自定义属性直接警觉缺 queue_redraw**：`_draw` 内读了哪些自定义属性，那些属性的 setter 就必须调 `queue_redraw()`。这是固定检查清单。
- **在 `_draw` 开头加 print 确认调用次数**：若只调用一次，100% 是缺 `queue_redraw`，不用查 Tween。
- **区分内置属性 vs 自定义属性**：`position`/`rotation`/`scale`/`modulate` 等内置属性变化会自动重绘（引擎处理）；自定义属性（`radius`/`alpha`/`progress` 等你声明的 var）不会——只有后者需要 setter + `queue_redraw()`。
- **GDScript property setter 语法**：`var prop: Type = default:` 后跟 `set(v):` 块，在 setter 里改值后调 `queue_redraw()`。Tween 的 `tween_property(self, "prop", ...)` 会走 setter。
- **与 `2026-10-08-godot-arrow-rendering-glow-effect` 的区别**：那条讲 `_draw` 的分层绘制技巧（发光层+主线+箭头），queue_redraw 是顺带提及；本条专讲"Tween 驱动 _draw 动画必须手动触发重绘"这个陷阱本身。
- **静态检查**：grep `_draw` 找到所有自定义绘制节点，对每个检查其 `_draw` 读取的属性是否有 setter 调 `queue_redraw`，若无 + 有 Tween/外部代码改该属性 → 标记为动画不更新风险。

## Applicability Boundaries

**适用**：
- Godot 4.x（3.x 同理）；Node2D 或 Control 的 `_draw()` 自定义绘制。
- `_draw()` 内读取自定义属性（非内置 position/rotation/scale 等）。
- 用 Tween / 外部代码 / 信号回调改变这些自定义属性，期望画面随属性变化刷新。

**不适用**：
- `_draw()` 内只读常量或内置变换属性（position/rotation/scale）——内置属性变化自动触发重绘。
- 不用 `_draw()` 而是用现成节点（Sprite/TextureRect/Polygon2D 等）做动画——这些节点的属性变化由引擎处理。
- 一次性静态绘制（不动画）——`_draw()` 只执行一次即可，无需 queue_redraw。

**边界**：
- `queue_redraw()` 是幂等的——同一帧内多次调用只触发一次重绘，不必担心重复调用开销。
- property setter 里调 `queue_redraw()` 要求节点已在场景树中（`is_inside_tree()` 为 true），否则 `queue_redraw()` 无效。若在 `_ready()` 之前改属性，需在 `_ready()` 里手动调一次 `queue_redraw()`。
- Tween 的 `tween_property` 走 setter 的前提是属性名拼写正确且属性是可见的（非下划线前缀的私有属性 Tween 也能访问，但建议用公开属性）。
- 若用 `_process` 里无条件 `queue_redraw()`，动画结束后记得 `set_process(false)` 或 `queue_free()`，避免无意义的每帧重绘。

## Evidence or Examples

项目 `card`（Godot 4.x 卡牌战斗游戏）格挡冲击波环动画（2026-11-03）：

- **需求**：盾抵消伤害时在受击点扩散一圈蓝色像素环 + 淡出，作为格挡反馈特效。
- **实现**：`scripts/battle/ui_controller.gd` 内 inner class `BlockRing extends Node2D`，`_draw()` 用 `draw_arc(Vector2.ZERO, radius, 0, TAU, 32, color, 2.0)` 绘制环，`radius`/`alpha` 由 Tween 驱动扩散淡出。
- **陷阱命中**：初版 `var radius: float` / `var alpha: float` 是普通属性，Tween 改了值但 `_draw` 不重绘，环静止在初始小圆不扩散。
- **修复**：改为 property setter：
  ```gdscript
  var radius: float = 6.0:
      set(v): radius = v; queue_redraw()
  var alpha: float = 1.0:
      set(v): alpha = v; queue_redraw()
  ```
  Tween 驱动 `radius` 6→40、`alpha` 1→0，每帧 setter 触发 `queue_redraw()`，`_draw` 重新执行，环平滑扩散淡出。
- **同 session 相关修复**：该 `BlockRing` 还涉及"飘字/特效挂稳定层而非目标节点"（见 `2026-11-03-floating-feedback-parent-free-destroys-child`）——`BlockRing` 也挂到 `root_node` 而非受击目标，避免目标被 `free()` 时连同特效一起销毁。