---
id: 2026-11-02-gdscript-object-dictionary-equality-type-mismatch
title: GDScript "Invalid operands 'Object' and 'Dictionary' in operator '=='"" 错误的静态定位——函数多态返回类型是常见根因
category: debugging
nature: methodology
created_at: 2026-11-02T15:44:11
updated_at: 2026-11-02T15:44:11
tags: [GDScript, type-mismatch, equality-operator, return-type-polymorphism, static-analysis, godot-runtime-error]
keywords: [Invalid operands, Object, Dictionary, operator '==', _get_target_at_position, _update_hover_highlight, 函数返回类型不一致, 多态返回类型, 类型不匹配比较, 静态代码定位, grep搜索比较运算符, enemy == hover_target, hover_target == player_manager]
problem_patterns: [function-returns-mixed-types-object-or-dictionary, equality-comparison-between-object-and-dictionary, polymorphic-return-type-leaks-into-caller-comparison]
source_sessions: [ses_e64f5ce81ffexLvXNVBLj0ktcJ]
project: card
severity: high
quality_score: 86
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-31-debug-print-script-error-silent-abort
  - 2026-11-02-autoload-missing-silent-callback-dump-tree-diagnosis
---

# GDScript "Invalid operands 'Object' and 'Dictionary' in operator '=='"" 错误的静态定位——函数多态返回类型是常见根因

## Scenario

GDScript 运行时报 `Invalid operands 'Object' and 'Dictionary' in operator '=='`，但错误堆栈可能未捕获（错误打印到 stdout/日志而非 TestDriver 的 `get_errors`），或堆栈指向 `==` 比较行但看不出哪侧是 Object 哪侧是 Dictionary。需要通过静态代码分析定位根因，而非依赖运行时堆栈。

典型触发条件：
- 项目中存在返回类型多态的函数（同一函数在不同分支返回 Object 或 Dictionary 或 null）。
- 该函数的返回值流入后续 `==` 比较表达式。
- 比较的一侧是确定类型（如遍历 Object 集合的元素），另一侧来自多态函数（可能是 Dictionary）。
- 运行时仅在特定分支（函数返回 Dictionary 的那条路径）触发，难以稳定复现。

## Key Signals

1. **错误消息 `Invalid operands 'Object' and 'Dictionary' in operator '=='`**：GDScript 的 `==` 运算符不支持 Object 与 Dictionary 之间的比较。错误消息直接指明两侧类型。
2. **`get_errors` 返回空但游戏行为异常**：TestDriver 的 `_error_log` 若未被 append 填充（只有 clear/duplicate），`get_errors` 返回空数组，错误实际只打印到 stdout/日志文件。此时需读日志而非依赖 `get_errors`。
3. **堆栈指向 `==` 行但类型来源不明**：堆栈给出比较所在行号，但不直接说明哪侧变量是 Object、哪侧是 Dictionary，需回溯变量来源。
4. **函数在多个 `return` 语句返回不同类型**：静态阅读函数体发现 `return {dict}` 与 `return some_object` 并存——这是类型多态的决定性证据。

## Essence

**根因链**：函数 `f()` 有多条返回路径，部分返回 Object 实例，部分返回 Dictionary 字面量 → 调用方 `var x = f(...)` 得到 Variant → 后续 `obj == x` 或 `x == obj` 比较时，若 `x` 恰好是 Dictionary 分支，GDScript 运行时检测到 Object vs Dictionary 比较报错。

**核心模式**：GDScript 是动态类型语言，函数返回值默认推断为 Variant。当函数设计上"按情况返回不同类型"（如命中 A 区域返回描述性 Dictionary，命中 B 区域返回场景节点 Object），调用方若用 `==` 与确定类型对象比较，就埋下类型不匹配的运行时炸弹。这种错误是**设计层面的类型不一致**，不是某行代码写错，而是函数契约不明确。

**与普通类型错误区别**：普通类型错误通常在编译期或首次调用即暴露；而多态返回类型错误只在"返回 Dictionary 的那条分支被触发后、结果流入比较"时才报错，可能长期潜伏。

## Approach

1. **从错误消息提取比较行号**：堆栈中 `at: <function> (res://path/to/script.gd:LINE)` 给出 `==` 所在行。若 `get_errors` 为空，读 Godot 日志文件（见 Evidence 中路径）。
2. **grep 搜索项目中所有 `==` 比较表达式**：
   ```bash
   rg '== ' scripts/ --include '*.gd' -n
   ```
   重点关注形如 `var_a == var_b` 且两侧变量类型来源不同的比较。
3. **回溯比较两侧变量来源**：
   - 对每个比较 `a == b`，追溯 `a` 和 `b` 的最近赋值点。
   - 若某侧来自函数调用 `var x = f(...)`，打开 `f` 的实现检查所有 `return` 语句。
   - **决定性信号**：`f` 中同时存在 `return {dict_literal}` 和 `return some_object` → `f` 是多态返回类型函数。
4. **确认多态返回值是否流入比较**：从 `f` 的调用点沿数据流追踪，确认返回值最终进入某个 `==` 比较表达式，且比较另一侧是确定类型 Object。
5. **定位具体触发分支**：分析 `f` 中哪条 `return` 返回 Dictionary（如 `return {"type": "enemy_dice", ...}`），该分支的触发条件即 bug 的运行时触发条件。
6. **验证候选根因**：构造触发该分支的输入（如鼠标悬停在敌方骰子区域），观察是否复现错误。若日志捕获到目标错误且堆栈指向候选比较行，确认根因。

## Faster Next Time

- **看到 `Invalid operands 'Object' and 'Dictionary'` 第一反应**：grep 搜索 `==` 比较 → 找返回类型多态的函数 → 确认数据流。不要先尝试运行时复现，静态分析更快。
- **审查函数返回类型一致性**：阅读任何函数时，扫一眼所有 `return` 语句是否返回同一类型。混用 `return {dict}` 和 `return object` 是红旗，即使当前调用方不用 `==` 比较，未来也可能踩雷。
- **`get_errors` 返回空不等于无错误**：TestDriver 的错误捕获依赖 `_error_log` 的 append 逻辑。若 `get_errors` 为空但游戏行为异常，直接读 Godot 日志文件（路径见 Evidence），不要纠结于 `get_errors`。
- **多态返回类型的修复方向**：统一返回类型（如始终返回 Dictionary 并在调用方用字段判断），或在比较前用 `is` 做类型守卫（`if x is Dictionary: ... else: obj == x`），或用 `is_instance_valid` / `is` 替代 `==` 做对象同一性比较。

## Applicability Boundaries

- **适用**：GDScript 运行时报 `Invalid operands 'X' and 'Y' in operator '=='`（X/Y 为 Object/Dictionary/Array 等不兼容类型），且堆栈指向 `==` 比较行。
- **适用**：函数返回类型多态（不同分支返回不同类型）是根因的场景。
- **不适用**：比较两侧类型明确且一致，错误来自其他原因（如 null 比较、已释放对象比较）——此时用 `is_instance_valid` 或 `== null` 检查。
- **不适用**：错误在编译期即暴露（GDScript 静态类型注解严格时）——此时按编译错误修复。
- **边界**：本经验针对 GDScript 动态类型特性；静态类型语言（C#/C++）在编译期即阻止此类比较，不会运行时才报错。
- **边界**：静态定位给出的是**候选根因**，需运行时堆栈最终确认。若日志中未捕获目标错误，候选根因仍需验证。

## Evidence or Examples

本项目（card，Godot 4.7.1）定位 `Invalid operands 'Object' and 'Dictionary'` 错误的静态分析过程：

**候选根因函数**（`scripts/battle/ui_controller.gd:1567`）——`_get_target_at_position` 返回类型多态：
```gdscript
func _get_target_at_position(pos: Vector2):
    # 分支1：命中敌方骰子 → 返回 Dictionary
    for enemy_idx in _enemy_dice_bars.keys():
        ...
        if rect.has_point(pos):
            return {"type": "enemy_dice", "enemy_index": enemy_idx, "slot_index": slot_idx}  # Dictionary
    # 分支2：命中敌人 → 返回 Object (EnemyUnit key)
    for enemy in current_enemy_nodes:
        ...
        if rect.has_point(pos):
            return enemy  # Object (EnemyUnit)
    # 分支3：命中玩家槽 → 返回 Object (PlayerManager)
    if _player_slot and is_instance_valid(_player_slot):
        ...
        if player_rect.has_point(pos):
            return player_manager  # Object (PlayerManager)
    # 分支4：未命中 → 返回 null
    return null
```

**流入比较**（`ui_controller.gd:1591`）——`_update_hover_highlight` 中 Object == Dictionary：
```gdscript
func _update_hover_highlight(hover_target) -> void:
    for enemy in current_enemy_nodes:  # enemy 是 Object (EnemyUnit)
        var enemy_node = current_enemy_nodes[enemy]
        if enemy_node.has_method("set_highlight_for_target"):
            enemy_node.set_highlight_for_target(enemy == hover_target)  # Object == Variant
    if _player_slot and _player_slot.has_method("set_highlight_for_target"):
        _player_slot.set_highlight_for_target(hover_target == player_manager)  # Variant == Object
```

当 `hover_target` 来自分支1（Dictionary）时，`enemy == hover_target` 即 `Object == Dictionary`，触发错误。

**触发路径**：`_on_card_drag_updated`（拖拽卡牌时每帧调用）→ `_get_target_at_position(current_pos)` 返回 Dictionary → `_update_hover_highlight(hover_target)` → `enemy == hover_target` 报错。即**拖拽卡牌时鼠标悬停在敌方骰子区域**触发。

**日志获取方式**（`get_errors` 返回空时）：
- Godot 日志文件路径：`C:\Users\<user>\AppData\Roaming\Godot\app_userdata\<project>\logs\godot.log`
- 日志含 `ERROR:` 行和 `GDScript backtrace` 堆栈，但本项目日志中该错误未被捕获（可能因错误在 `_process` 每帧触发后被抑制，或错误级别未写入日志）。

**静态定位的局限性**：本次分析定位了候选根因（`_get_target_at_position` 返回类型多态 + `_update_hover_highlight` 中 `==` 比较），但运行时未在日志中捕获目标错误堆栈确认。候选根因仍需通过构造"拖拽卡牌悬停敌方骰子"的精确触发条件来验证。另一个候选比较点 `effect_resolver.gd:413` 的 `play.get("source", null) == enemy` 中 source 和 enemy 均为 Object，不太可能触发 Object==Dictionary。