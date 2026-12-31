# GDScript Array 元素类型推断为 Variant 陷阱

## 问题

从 `Array` 取元素时，GDScript 的类型推断 `:=` 会将变量推断为 `Variant`，在严格模式下报错：

```gdscript
var col_counts: Array = [3, 2, 3]
var cnt := col_counts[c]  # 编译错误：Cannot infer type of "cnt" variable because the value doesn't have a set type.
```

## 原因

Godot 4 的 `Array` 是动态类型容器，元素类型在编译时未知。`Array[c]` 返回 `Variant`，`:=` 无法推断具体类型。

## 解决方案

用显式类型声明代替 `:=`：

```gdscript
var cnt: int = col_counts[c]        # 明确声明为 int
var has_stagger: bool = (c % 2 == 1 and col_counts[c] == col_counts[c - 1])
var content_h: float = cnt * SLOT_H + max(0, cnt - 1) * col_sep
var top_offset: float = max(0.0, (AREA_H - content_h) / 2.0)
var y: float = top_offset
```

## 相关

- 类型化数组 `Array[int]` 可避免此问题，但需在声明时指定类型
- `Dictionary` 的值也有同样问题：`var v := dict[key]` 推断为 Variant
- 项目中已有类似陷阱记录：`project_gdscript_type_inference.md`（dx/dy/mouse_offset 等变量推断失败）
