# Edit 工具缩进不匹配导致代码脱离循环作用域

## 问题

使用 Edit 工具修改 GDScript 代码时，如果 `oldString`/`newString` 的缩进与周围代码结构不匹配，替换后代码块可能脱离 for 循环作用域，导致 "Identifier not declared" 编译错误。

## 具体案例

修改 `battle_controller.gd` 拦截检测时，`oldString` 中 `if _is_intercept_pair` 的缩进比 `var play_b` 少一个 tab。替换后，`if` 块脱离了 for 循环，导致 `play_b` 变量不在作用域内，报 "Identifier not declared" 错误。

## 根因

GDScript 用缩进定义块作用域（类似 Python）。Edit 工具做纯文本替换，不感知语法结构。如果替换文本的缩进层级与目标位置不匹配，代码会移入或移出不同的块作用域。

## 排查方法

- 错误信息 "Identifier not declared" 指向某变量，但变量定义明明存在 → 检查变量定义和使用是否在同一作用域（同一缩进层级）
- 对比修改前后的缩进结构，确认 for/if/while 块的边界未被破坏

## 预防

- Edit 工具的 `oldString` 必须精确匹配目标代码的缩进（包括 tab vs 空格）
- 替换后用 `py_compile` 或 Godot headless 检查编译是否通过
- 对于多层嵌套代码的修改，优先用更小的、缩进明确的片段做替换
