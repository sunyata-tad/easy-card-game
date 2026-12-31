# 容器类型切换：类型注解同步

当把一个容器节点从 HBoxContainer 改为 VBoxContainer（或反向）时，除了 [container-separation-diagnosis.md](container-separation-diagnosis.md) 讲的 size_flags 方向外，**还必须同步更新所有引用该容器的类型注解**，否则 GDScript 报：

```
Parser Error: Value of type "VBoxContainer" cannot be assigned to a variable of type "HBoxContainer".
```

## 需要检查的三处

1. **类成员变量声明**：`var _bar: HBoxContainer = null` → `var _bar: BoxContainer = null`
2. **函数参数类型**：`func _position(bar: HBoxContainer, ...)` → `func _position(bar: BoxContainer, ...)`
3. **局部变量推断**：`var bar = VBoxContainer.new()` 无类型注解时推断为 VBoxContainer，通常 OK；但若被赋给有注解的变量则触发上述错误。

## 用共同基类而非具体类型

- HBoxContainer 和 VBoxContainer 的共同基类是 **BoxContainer**（有 `alignment`、`add_theme_constant_override("separation", ...)` 等布局 API）。
- 若只需 Container 级 API（add_child/z_index/queue_free），用 Container 也行，但 BoxContainer 更精确（保留 alignment）。
- **不要**用具体子类类型注解存另一种子类实例。

## 实例（2026-10-30）

把骰子栏从横排 HBoxContainer 改竖排 VBoxContainer：
- `ui_controller.gd:22` `var _dice_bar: HBoxContainer` → `BoxContainer`
- `ui_controller.gd:543` `func _position_bar_above(bar: HBoxContainer, ...)` → `bar: BoxContainer`
- 改后 `bar.alignment = BoxContainer.ALIGNMENT_CENTER`、`add_theme_constant_override`、`z_index`、`add_child` 全部可用（BoxContainer/Node API）。

## 验证

改完用 `godot --headless --quit --path .` 编译检查，EXIT=0 即通过。
