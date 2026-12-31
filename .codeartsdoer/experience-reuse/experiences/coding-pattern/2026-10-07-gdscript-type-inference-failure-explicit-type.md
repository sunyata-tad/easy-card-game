---
id: 2026-10-07-gdscript-type-inference-failure-explicit-type
title: GDScript `:=` 类型推断失败报 "Cannot infer type" 时改用显式类型标注
category: coding-pattern
nature: pitfall
created_at: 2026-10-07T02:35:00
updated_at: 2026-10-07T02:48:46
tags: [Godot 4, GDScript, 类型推断, 静态类型, 编译错误]
keywords: [Godot 4, GDScript, type inference, Cannot infer type, :=, explicit type, float, Variant, InputEvent, global_position, 隐式类型推断失败, 显式类型标注]
problem_patterns: [GDScript := 推断失败, 减法结果类型无法推断, 涉及 InputEvent 属性的表达式推断失败]
source_sessions: [ses_eed8d047bffeQ2Q8AUbI0XvXIw]
project: card
severity: low
quality_score: 82
utility_score: 82
hit_count: 1
last_hit_at: 2026-10-30T19:41:53
low_quality_hit_count: 0
tier: A
related_experiences: [2026-10-07-hand-zone-drag-scroll-overflow]
---

# GDScript `:=` 类型推断失败报 "Cannot infer type" 时改用显式类型标注

## Scenario

GDScript 4.x 鼓励使用 `:=` 进行类型推断（`var x := 1.0` 推断为 float），既享受静态类型的好处又少写类型名。但在某些表达式中，编译器无法静态推断右值类型，报错 `Cannot infer type of variable "x". The right side has no valid type.`，导致编译失败。这种情况常出现在涉及 `InputEvent` 属性访问、Variant 参与的算术、或方法返回类型未标注的链式调用中。

## Key Signals

- 编译报错：`Cannot infer type of variable "dx". The right side has no valid type.`
- 出现在 `var dx := event.global_position.x - _hand_drag_scroll_last_x` 这类语句
- `event` 参数类型是 `InputEvent`（基类），其 `global_position` 属性在基类上不存在（只有 `InputEventMouse` 子类才有），编译器无法推断 `.x` 的类型
- 或 `_hand_drag_scroll_last_x` 未声明类型（Variant），`float - Variant` 结果类型无法静态推断

## Essence

**`:=` 的类型推断是编译期的静态推断，不是运行期推导**。当右值表达式中任一操作数的类型在编译期不可确定（Variant、未标注返回类型的方法、基类上不存在的属性），推断就会失败。

GDScript 的 `InputEvent` 是所有输入事件的基类，`global_position` 只定义在 `InputEventMouse` 上。在 `_gui_input(event: InputEvent)` 回调中直接访问 `event.global_position` 时，编译器只看到 `InputEvent` 类型，找不到 `global_position` 属性，推断失败。

**解决方法**：不用 `:=`，改用显式类型标注 `var dx: float = ...`。显式标注告诉编译器"我知道这是 float，你不用推断"，绕过推断失败。前提是运行时右值确实能转换为该类型。

## Approach

1. **遇到 `Cannot infer type` 时，把 `:=` 改为显式类型标注**：
   ```gdscript
   # ❌ 推断失败
   var dx := event.global_position.x - _hand_drag_scroll_last_x

   # ✅ 显式标注
   var dx: float = event.global_position.x - _hand_drag_scroll_last_x
   ```

2. **更规范的做法：先向下转型再访问子类属性**：
   ```gdscript
   func _gui_input(event: InputEvent) -> void:
       if event is InputEventMouseMotion:
           var mouse_event := event as InputEventMouseMotion
           var dx: float = mouse_event.global_position.x - _hand_drag_scroll_last_x
   ```
   这样 `mouse_event` 类型是 `InputEventMouseMotion`，`global_position` 属性存在，`:=` 也能推断成功。

3. **确保参与算术的变量都有类型标注**，避免 Variant 污染推断链：
   ```gdscript
   var _hand_drag_scroll_last_x: float = 0.0  # 不要写 var _hand_drag_scroll_last_x = 0.0（虽然能推断，但成员变量最好显式）
   ```

4. **方法返回类型若被 `:=` 消费，必须标注返回类型**：
   ```gdscript
   # ❌ 调用方 var x := _calc_offset() 推断失败
   func _calc_offset():
       return 1.0

   # ✅ 标注返回类型
   func _calc_offset() -> float:
       return 1.0
   ```

## Faster Next Time

- **第一反应**：看到 `Cannot infer type` 不要纠结为什么推断不出，直接把 `:=` 改成 `: <类型> =`
- 涉及 `InputEvent` 回调的属性访问，先 `if event is InputEventMouseMotion:` 向下转型再访问
- 成员变量统一用 `var x: float = 0.0` 显式标注，不用 `:=`（成员变量 `:=` 推断在某些 Godot 版本有 bug）
- GDScript 的 `:=` 推断能力弱于 Rust/TypeScript，遇到方法返回值、属性链、Variant 参与时优先显式标注
- 编译器报错行号指向 `:=` 那行，但根因可能在右值的某个操作数类型不确定，逐个检查右值的子表达式

## Applicability Boundaries

- **适用**：Godot 4.x GDScript 中使用 `:=` 遇到 `Cannot infer type` 编译错误
- **适用**：涉及 `InputEvent` 基类回调、Variant 参与的算术、未标注返回类型的方法调用
- **不适用**：Godot 3.x（GDScript 3 的类型系统不同，`:=` 语法也不同）
- **不适用**：右值类型确实不确定（如返回 Union 类型），此时显式标注可能掩盖运行时类型错误
- **边界**：显式标注 `var x: float = ...` 时，若右值运行时是 int，GDScript 会隐式转 float，不会报错；但 `var x: int = 1.5` 会截断，需注意
- **边界**：向下转型 `event as InputEventMouseMotion` 若 event 不是该类型会返回 null，必须配合 `if event is ...:` 守卫

## Evidence or Examples

- 项目 `card` 中 `scripts/ui/card_ui.gd` 手牌拖动滚动处理：
  ```gdscript
  var dx := event.global_position.x - _hand_drag_scroll_last_x  # 报 Cannot infer type
  ```
  改为：
  ```gdscript
  var dx: float = event.global_position.x - _hand_drag_scroll_last_x
  ```
- 根因：`_gui_input(event: InputEvent)` 中 `event` 是基类，`global_position` 只在 `InputEventMouse` 子类上定义，编译器无法推断 `.x` 类型
- 相关经验 `2026-10-07-hand-zone-drag-scroll-overflow` 的拖动滚动实现中遇到此问题