---
id: 2026-10-30-dead-code-removal-hidden-side-effects
title: 死代码清理的两个隐蔽副作用——调用点残留致运行时崩溃 + 依赖逻辑未同步致静默错误
category: coding-pattern
nature: pitfall
created_at: 2026-10-30T12:52:28
updated_at: 2026-10-30T12:52:28
tags: [死代码清理, 运行时崩溃, 静默错误, 依赖同步, GDScript]
keywords: [dead code removal, residual call site, runtime crash, dependency logic stale, empty collection calculation, silent error, grep all callers, _player_queued_plays, energy not deducted, GDScript no compile check, 调用点残留, 运行时崩溃, 依赖逻辑未同步, 静默错误, 空集合计算]
problem_patterns: [删除方法定义后遗漏调用点导致运行时崩溃, 删除数据结构后依赖该结构的计算逻辑未更新导致静默错误]
source_sessions: [ses_e77b42147ffef6DCw11pbdkrpr]
project: card
severity: high
quality_score: 80
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-26-gdscript-dead-code-three-patterns
  - 2026-09-09-dead-code-removal-systematic-flow
  - 2026-10-30-git-commit-backtrack-design-intent-review
---

# 死代码清理的两个隐蔽副作用——调用点残留致运行时崩溃 + 依赖逻辑未同步致静默错误

## Scenario

死代码清理不仅是"删除未使用的代码"，还需处理删除后的**两类副作用**。GDScript 无编译期未使用检测，删除后不会编译报错，问题只在运行时暴露——这使得副作用尤为隐蔽：

1. **调用点残留（显性崩溃）**：删除方法定义 `_queue_player_card`，但某处仍调用 `_queue_player_card(...)`——运行时崩溃 `Invalid call. Nonexistent function`。
2. **依赖逻辑未同步（隐性错误）**：删除数据结构 `_player_queued_plays`，但 `_update_new_flow_hud` 仍遍历 `_player_queued_plays` 计算能量——集合为空，能量始终不扣减，无任何报错。

典型触发条件：
- 删除"看起来未使用"的方法/变量，但实际有调用点/依赖逻辑未一并清理。
- 删除数据结构后，依赖该结构的计算逻辑仍存在，但因集合为空/引用为 null 而静默产生错误结果。
- GDScript 项目（无编译期检查，Grep 是唯一静态验证手段）。

## Key Signals

1. **运行时崩溃 `Nonexistent function`/`Invalid call`**：删除方法后调用点残留，运行到该行即崩溃——这是显性的，但只在运行到该代码路径时才触发。
2. **功能静默失效**：删除数据结构后依赖逻辑未更新，计算结果错误但无报错——如能量显示始终不扣减、计数始终为 0、列表始终为空。
3. **`grep` 残留非零**：删除符号后 `grep <symbol_name>` 全项目仍有匹配——调用点或依赖逻辑未清理。
4. **测试通过但功能错误**：日志断言通过（因为数据层正确），但实际 UI/行为错误——依赖逻辑的静默错误需功能测试才能发现。

## Essence

死代码清理的副作用源于**删除粒度不完整**——删除了"定义"但遗漏了"调用点"或"依赖逻辑"：

### 副作用一：调用点残留（显性崩溃）

删除方法 `_queue_player_card` 定义后，调用点 `_queue_player_card(pending_card, enemy)` 仍在——GDScript 不报编译错误，运行到该行崩溃。

```
删除: func _queue_player_card(...)  ✓
遗漏: _queue_player_card(pending_card, enemy)  ✗ → 运行时崩溃
```

**根因**：删除方法时只删了定义，未 grep 全项目所有调用点。GDScript 的 `func` 删除不会标记调用点为错误（动态语言特性）。

### 副作用二：依赖逻辑未同步（隐性错误）

删除数据结构 `_player_queued_plays`（数组），但 `_update_new_flow_hud` 中 `for p in _player_queued_plays: remaining_energy -= p.card.cost` 仍遍历它——集合为空，循环不执行，`remaining_energy` 始终等于 `player_manager.energy`，能量显示不扣减。

```
删除: var _player_queued_plays: Array = []  ✓
遗漏: for p in _player_queued_plays: ...  ✗ → 空集合，计算静默错误
```

**根因**：数据结构被另一个机制（`ui_controller.get_loaded_plays()`）取代后，依赖旧数据结构的计算逻辑未更新为新数据源。这不是"调用点残留"（`_player_queued_plays` 仍声明存在），而是"依赖逻辑引用了已废弃的数据源"。

## Approach

1. **删除方法前 grep 所有调用点**：`grep -rn "<method_name>(" --include="*.gd"` 找出全部调用，逐一删除或更新为新方法。
2. **删除数据结构前 grep 所有读写点**：`grep -rn "<variable_name>" --include="*.gd"` 找出全部引用，区分"写入点"（可删）和"读取/计算点"（需更新为新数据源）。
3. **识别"依赖逻辑未同步"**：删除数据结构后，检查所有遍历/读取该结构的逻辑——若逻辑仍引用旧结构，需更新为新数据源或删除（若逻辑本身已废弃）。
4. **功能测试验证（非仅语法检查）**：`--headless --quit` 只验证语法，不验证功能。对涉及 UI 显示/数值计算的清理，需功能测试（如实际出牌后检查能量是否扣减）。
5. **删除后立即 grep 闭环**：每删一个符号，立即 `grep <symbol_name>` 确认零残留——不要批量删完再统一搜索。

## Faster Next Time

- **删除方法 = 删定义 + 删全部调用点**：GDScript 无编译期检查，`grep <method_name>(` 是唯一验证手段，不可省略。
- **删除数据结构 = 删声明 + 更新所有依赖逻辑**：依赖逻辑不会自动报错，需主动找出并更新为新数据源——问"谁还在读这个结构？读到空值会怎样？"
- **功能测试 > 语法检查**：`--headless --quit` 通过不代表功能正确——静默错误（空集合计算）只有功能测试能发现。
- **"看起来未使用"≠"未使用"**：GDScript 中 `call("method_name")`、信号 `connect("method_name", ...)` 等字符串引用 grep 方法名仍可覆盖，但 `Callable(self, "method_name")` 需额外检查。

## Applicability Boundaries

- **适用**：GDScript/Godot 4 项目（无编译期未使用检测）；任何动态语言项目（Python、JS）的死代码清理；删除方法/数据结构后需验证副作用。
- **不适用**：静态语言（C#/Java/Rust）有编译期未使用检测和调用点检查，删除方法时编译器会报错——副作用一不存在；副作用二（依赖逻辑未同步）仍可能存在但更易发现。
- **副作用二的判断**：数据结构被新机制取代（如 `_player_queued_plays` 被 `get_loaded_plays()` 取代）时，依赖旧结构的逻辑必须更新——这是"重构未完成"的信号，而非"死代码"。

## Evidence or Examples

本项目（Godot 4.7.1 卡牌游戏 `card`）的死代码清理踩中两个副作用：

**副作用一（调用点残留→崩溃）**：
- 删除 `_queue_player_card` 方法定义（提交 `9c3afc47`），但 `battle_controller.gd:705` 仍调用 `_queue_player_card(pending_card, enemy)`。
- **发现方式**：grep 验证时发现残留调用点——若未 grep 直接运行，运行到 PLAYER_SELECT 阶段会崩溃 `Invalid call. Nonexistent function '_queue_player_card'`。
- **修复**：删除 L704-706 的调用代码块（新流程下 `single_enemy` 目标由 `get_loaded_plays` 自动选第一个存活敌人，不需要 `pending_card` 队列）。

**副作用二（依赖逻辑未同步→静默错误）**：
- 删除 `_player_queued_plays` 的写入逻辑（`_queue_player_card` 方法），但 `_update_new_flow_hud` 仍遍历空的 `_player_queued_plays` 计算剩余能量。
- **后果**：`remaining_energy = player_manager.energy`（循环不执行），能量显示始终不扣减——无报错，仅功能错误。
- **发现方式**：代码审查时发现 `_update_new_flow_hud` 引用 `_player_queued_plays`，但该集合不再被填充。
- **修复**：改为基于 `ui_controller.get_loaded_plays()` 计算：`for p in ui_controller.get_loaded_plays(): remaining_energy -= p.card.cost`。

**验证**：`test_dice_fill` 功能测试通过（装载→卸载→手牌恢复→get_loaded_plays 正常），语法检查通过。