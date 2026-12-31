# Node2D _draw 动画须 property setter 调 queue_redraw()

## 问题

用 `Node2D._draw()` 画自定义图形（圆环、线条、渐变形状），再用 Tween 驱动属性（radius/alpha/thickness）做动画时，`_draw` 只在节点首次进入树时画一次，之后 Tween 改属性**不会自动重绘**，动画完全不显示（静态画一帧）。

## 原因

`Node2D`（及 `CanvasItem`）不像 `Control` 那样在布局/属性变化时自动失效重绘。`_draw` 只在 `queue_redraw()` 被调用后下一帧才重新执行。Tween 直接 `tween_property(node, "radius", ...)` 改属性值，但没人调 `queue_redraw()`，引擎不知道要重绘。

## 修复模式

给 Tween 驱动的属性加 **property setter**，setter 里调 `queue_redraw()`：

```gdscript
class BlockRing extends Node2D:
    var radius: float = 6.0:
        set(v):
            radius = v
            queue_redraw()
    var alpha: float = 1.0:
        set(v):
            alpha = v
            queue_redraw()
    const RING_COLOR := Color(0.45, 0.75, 1.0)
    func _draw():
        draw_arc(Vector2.ZERO, radius, 0.0, TAU, 28,
                 Color(RING_COLOR.r, RING_COLOR.g, RING_COLOR.b, alpha), 2.5, true)
```

驱动侧：
```gdscript
var ring := BlockRing.new()
root_node.add_child(ring)
ring.global_position = center
var tween = root_node.create_tween()
tween.tween_property(ring, "radius", 20.0, 0.28)        # setter 触发 queue_redraw
tween.parallel().tween_property(ring, "alpha", 0.0, 0.32)
tween.tween_callback(ring.queue_free)
```

## 注意

- setter 里 `queue_redraw()` 在 `add_child` 之前被调（如初始赋值）会警告/无效，但 Tween 在 add_child 之后才改属性，安全。
- 若属性由 `_process` 每帧改而非 Tween，也可在 `_process` 末尾调一次 `queue_redraw()`，但 setter 方式更精确（只在值变时重绘）。
- `Control` 的 `_draw` 同样需要 `queue_redraw()`，但 Control 布局变化时常自动失效；Node2D 完全手动，更容易踩坑。

## 适用范围

任何 `_draw` + Tween/属性驱动的动画：冲击波环、动态连线、渐变图形、雷达扫描线、范围指示圈。只要图形参数会变且用 _draw 绘制，就必须在参数 setter 里 queue_redraw()。
