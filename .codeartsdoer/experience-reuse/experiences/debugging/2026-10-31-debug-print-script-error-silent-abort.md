---
id: 2026-10-31-debug-print-script-error-silent-abort
title: 调试print中无效属性访问触发SCRIPT ERROR静默中断整个函数
category: debugging
nature: pitfall
created_at: 2026-10-31T17:27:28
updated_at: 2026-10-31T17:27:28
tags: [debug-print, script-error, silent-abort, gdscript, property-access]
keywords: [SCRIPT ERROR, 静默中断, 调试print, 无效属性访问, 函数不执行, 日志可见错误, card.card_name, 排查方法]
problem_patterns: [调试代码引入错误导致函数静默中断, print中属性访问失败]
source_sessions: [unknown]
project: card
severity: high
quality_score: 90
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences: []
---

# 调试print中无效属性访问触发SCRIPT ERROR静默中断整个函数

## Scenario

为排查bug在函数中添加 `print(card.card_name)` 调试输出。添加后函数似乎完全不执行（后续逻辑无效果），但代码逻辑本身正确。移除print后函数恢复正常。此现象极易误导：以为函数逻辑有bug，实际是调试print引入了错误。

## Key Signals

1. **反直觉现象**：添加print后函数"不执行"，移除后正常——print本应只读不写，不应影响逻辑。
2. **关键证据**：游戏日志（Godot输出）中有 `SCRIPT ERROR: Invalid get index 'card_name' (on base: 'Card')`，但该错误不中断游戏运行，容易被忽略。
3. **误导方向**：最初怀疑函数逻辑、信号连接、调用时序，耗费大量时间排查正确代码。

## Essence

GDScript中，`print()` 参数表达式若触发运行时错误（如访问不存在的属性），Godot 抛出 `SCRIPT ERROR` 并**静默中断当前函数的后续执行**。函数并非"不执行"，而是在print行中断，后续代码全部跳过。

机制：
- `print(card.card_name)` 中 `card.card_name` 属性不存在（实际属性是 `card.name`）
- 属性访问触发 `SCRIPT ERROR`
- Godot 中断当前函数，返回到调用者
- 游戏继续运行（非致命错误），但函数副作用未发生
- 日志中的错误被淹没在其他输出中，不易察觉

反直觉点：print看似"无害的读取"，但其参数求值可触发错误并中断函数。

## Approach

1. **怀疑print引入错误时，检查游戏日志**：搜索 `SCRIPT ERROR`，确认是否有属性访问失败。
2. **验证属性名**：用 `print(card.get_property_list())` 或查脚本定义确认属性名，而非凭记忆。
3. **安全print模式**：调试时用 `print("debug: ", card)` 先打印对象本身，确认类型；再用 `if "card_name" in card: print(card.card_name)` 守卫属性访问。
4. **二分定位**：若函数"不执行"，在函数开头加print确认是否进入；逐步后移print定位中断行。
5. **移除调试print后复测**：确认bug是否由调试代码引入，而非原逻辑。

## Faster Next Time

- **函数"不执行"先查SCRIPT ERROR**：不要先怀疑逻辑，先grep日志 `SCRIPT ERROR`，5秒可定位。
- **调试print用守卫**：`if "attr" in obj: print(obj.attr) else: print("attr missing")`，避免调试代码引入错误。
- **属性名不凭记忆**：用 `get_property_list()` 或查脚本，属性名拼错是高频错误。
- **调试代码也是代码**：print的参数表达式与正常代码同等执行，可触发错误、中断函数。

## Applicability Boundaries

- 适用：GDScript/Godot 4、函数静默不执行、调试print后行为变化
- 不适用：Python/JS等print不中断函数的语言、显式致命错误（游戏崩溃）

## Evidence or Examples

- 项目文件：`scripts/battle/ui_controller.gd` 等多处
- 实例：`print(card.card_name)` 实际属性为 `card.name`，触发 `SCRIPT ERROR: Invalid get index 'card_name' (on base: 'Card')`
- 日志位置：Godot编辑器输出面板或运行时stdout，需主动搜索 `SCRIPT ERROR`
- 教训：排查"函数不执行"时耗时检查逻辑/信号/时序，实际是调试print引入错误，应先查日志