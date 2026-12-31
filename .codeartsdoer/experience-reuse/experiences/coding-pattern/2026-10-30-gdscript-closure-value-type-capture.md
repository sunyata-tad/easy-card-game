---
id: 2026-10-30-gdscript-closure-value-type-capture
title: GDScript 闭包捕获值类型是值副本而非引用
category: coding-pattern
nature: pitfall
created_at: 2026-10-30T16:47:20
updated_at: 2026-10-30T16:55:19
tags: [GDScript, closure, value-type, Godot, counterintuitive, capture-semantics]
keywords: [GDScript, closure capture, value type, reference type, int, float, Dictionary, Array, counter, signal count, Godot 4, capture-by-value, capture-by-reference]
problem_patterns: [closure-captures-value-copy, mutable-wrapper-for-counter]
source_sessions: [ses_e74db77ecffeNxQ4H3bGBzbWFf]
project: card
severity: medium
quality_score: 90
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-30-gdscript-closure-captures-object-reference-not-value
---

# GDScript 闭包捕获值类型是值副本而非引用

## Scenario
在 GDScript（Godot 4）中用闭包/lambda 统计信号发射次数、回调触发次数，或在闭包内修改外部计数器时，发现闭包内的修改不会反映到外部，或外部修改不反映到闭包内。

## Key Signals
- 闭包内 `counter += 1` 后，外部读取 `counter` 仍为初始值。
- 信号连接的 lambda 回调中累加计数器，测试断言计数器为 0。
- 无编译错误、无运行时异常，属于静默失败。

## Essence
GDScript 中 `int`、`float`、`bool`、`String` 等值类型被闭包捕获时，捕获的是**值的副本**，而非引用。闭包内对该变量的修改不会影响外部变量，反之亦然。这与 Python 闭包对不可变类型的捕获行为类似，但与 JavaScript 闭包对 `let`/`const` 的捕获（共享绑定）不同。

`Dictionary` 和 `Array` 是引用类型，闭包捕获的是引用，内外修改共享同一对象。

## Approach
1. **识别陷阱**：闭包/lambda 内修改的外部变量是 `int`/`float`/`bool`/`String` 等值类型时，即可确认命中此陷阱。
2. **用可变容器包装**：将计数器放入 `Dictionary` 或 `Array` 中，闭包捕获容器的引用：
   ```gdscript
   # 错误：值类型捕获副本
   var count = 0
   obj.signal_name.connect(func(): count += 1)
   obj.signal_name.emit()
   print(count)  # 仍是 0

   # 正确：用 Dictionary 包装，引用类型捕获引用
   var counter = {"count": 0}
   obj.signal_name.connect(func(): counter.count += 1)
   obj.signal_name.emit()
   print(counter.count)  # 1
   ```
3. **替代方案**：若计数器是对象属性，可直接修改属性（对象本身是引用）；或改用 `Array.append()` 记录每次事件再取 `size()`。

## Faster Next Time
- 代码审查检查清单：闭包内出现 `+=`、`-=` 对 `int`/`float` 变量时，立即确认该变量是否用容器包装。
- 在测试中统计信号发射次数时，默认使用 `{"count": 0}` 字典模式，避免值类型陷阱。
- 静默信号：若闭包内修改不反映到外部且无报错，第一时间怀疑值类型捕获副本。

## Applicability Boundaries
- **适用**：GDScript（Godot 4）闭包/lambda 捕获 `int`/`float`/`bool`/`String` 等值类型。
- **不适用**：闭包捕获 `Dictionary`/`Array`/`Object` 等引用类型（共享引用）；修改对象属性（属性访问通过引用）。
- **不适用**：JavaScript 的 `let`/`const` 闭包捕获（共享绑定，非值副本）。

## Evidence or Examples
- 项目 `card` 的回归测试 `test_regression.gd` 测试4 中，用 `var count = 0` 在 lambda 内统计 `buff_applied` 信号发射次数，emit 后 `count` 仍为 0。改用 `var counter = {"count": 0}` 后计数正确。
- 该行为是 GDScript 值类型语义的固有问题，非 Godot 版本 bug。