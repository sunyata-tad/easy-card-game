---
id: 2026-11-02-testdriver-play-card-vs-play-to-target-drag-coverage
title: TestDriver 的 play_card+select_enemy_dice 不触发拖拽 hover 逻辑链——测试拖拽相关代码须用 play_to_target
category: testing
nature: pitfall
created_at: 2026-11-02T15:56:52
updated_at: 2026-11-02T15:56:52
tags: [TestDriver, play_card, play_to_target, select_enemy_dice, drag-logic, hover-highlight, signal-path, coverage-gap]
keywords: [TestDriver, play_card, play_to_target, select_enemy_dice, card_clicked, card_dropped, load_card_to_dice, is_dragging, _on_card_drag_updated, _on_card_drag_ended, _update_hover_highlight, _get_target_at_position, 拖拽逻辑, hover 高亮, 信号路径, 覆盖差异, is_player_select]
problem_patterns: [testdriver-convenience-command-skips-drag-pipeline, signal-path-divergence-between-commands, drag-hover-logic-not-covered-by-play-card]
source_sessions: [ses_e64d11bd6ffeok7kCKt5RdjrKm]
project: card
severity: medium
quality_score: 78
hit_count: 1
last_hit_at: 2026-11-03T15:48:37
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-11-02-testdriver-end-turn-hardcoded-button-text
  - 2026-11-02-gdscript-object-dictionary-equality-type-mismatch
  - 2026-11-01-autonomous-battle-play-card-operation-pitfalls
---

# TestDriver 的 play_card+select_enemy_dice 不触发拖拽 hover 逻辑链——测试拖拽相关代码须用 play_to_target

## Scenario

用 TestDriver 自动化测试战斗出牌流程时，常用 `play_card`（点击手牌装载到骰子）+ `select_enemy_dice`（选敌方骰子为目标）的命令组合。这对组合能完成"装载卡牌 + 选目标"的功能性操作，但**不经过拖拽 hover 逻辑链**（`_on_card_drag_updated` → `_update_hover_highlight` → `_get_target_at_position`）。当 bug 恰好位于拖拽 hover 路径上（如 hover 高亮中的类型不匹配比较），用此组合测试永远无法触发，导致"功能正常但 bug 未复现"的假象。

典型触发条件：
- bug 位于拖拽过程的 hover/高亮/箭头更新逻辑中（每帧 `_on_card_drag_updated` 调用的代码）。
- 测试者用 `play_card` + `select_enemy_dice` 组合模拟出牌，期望覆盖全部交互路径。
- `play_card` 走 `card_clicked` 信号直达 `load_card_to_dice`，`select_enemy_dice` 直接 emit `gui_input`，两者都不设置 `is_dragging = true`。

## Key Signals

1. **`play_card` + `select_enemy_dice` 功能成功但目标 bug 未触发**：卡牌正确装载、目标正确选择、结算正常执行，但预期复现的运行时错误（如 `Invalid operands`）从未出现在日志中。
2. **bug 位置在 `_on_card_drag_updated` / `_update_hover_highlight` / `_get_target_at_position` 中**：静态分析定位的候选根因处于拖拽 hover 更新路径，而非装载/结算路径。
3. **`is_dragging` 在 play_card 路径中始终为 false**：`play_card` emit `card_clicked` 信号 → `_on_ui_card_clicked` → `load_card_to_dice`，此路径不设置 `is_dragging`，而 `_on_card_drag_updated` 首行 `if not is_dragging: return` 直接跳过。

## Essence

TestDriver 提供两种模拟出牌的方式，它们经过**不同的信号路径**，覆盖不同的代码分支：

**路径 A：`play_card` + `select_enemy_dice`（便捷命令组合）**
```
play_card → emit "card_clicked" → _on_ui_card_clicked → load_card_to_dice
select_enemy_dice → emit "gui_input" → _set_dice_target
```
- 直达装载逻辑，不设置 `is_dragging`。
- 不触发 `_on_card_drag_started` / `_on_card_drag_updated` / `_on_card_drag_ended`。
- 不触发 `_update_hover_highlight` / `_get_target_at_position`（hover 高亮逻辑）。
- 覆盖：装载 + 选目标 + 结算。

**路径 B：`play_to_target`（模拟拖拽到目标）**
```
play_to_target → 设置 is_dragging=true → _on_card_drag_updated(每帧) → _on_card_drag_ended
```
- 经过完整拖拽生命周期。
- 触发 `_on_card_drag_updated` → `_update_hover_highlight` → `_get_target_at_position`。
- 覆盖：拖拽 + hover 高亮 + 装载 + 选目标 + 结算。

**核心差异**：路径 A 是"功能捷径"，路径 B 是"交互全链路"。功能测试用 A 即可，但测试拖拽/hover/高亮相关 bug 必须用 B，否则 bug 所在代码永远不会被执行。

## Approach

1. **判断 bug 位置决定命令选择**：
   - bug 在装载/结算/状态机逻辑 → 用 `play_card` + `select_enemy_dice`（更简洁）。
   - bug 在拖拽/hover/高亮/箭头/`_get_target_at_position` 逻辑 → 用 `play_to_target`。
2. **用 `play_to_target` 模拟拖拽到敌方骰子**：
   ```json
   {"cmd": "play_to_target", "args": {"card": "斩击", "enemy_index": 0, "slot_index": 0}}
   ```
   该命令预期设置 `is_dragging=true` 并调用 `_on_card_drag_ended`，经过 hover 高亮链。
3. **验证拖拽逻辑是否被触发**：在 `_on_card_drag_updated` 或 `_update_hover_highlight` 中加临时 `print("[DRAG] hover update")`，用 `play_card` 测试应无输出，用 `play_to_target` 测试应有输出。或检查日志中是否出现拖拽路径的错误。
4. **若 `play_to_target` 命令不存在或行为不符预期**：检查 `test_driver.gd` 中 `_cmd_play_to_target` 的实现，确认它确实设置 `is_dragging` 并调用拖拽回调，而非又走 `card_clicked` 捷径。若实现不完整，可能需扩展 TestDriver 命令。
5. **静态确认信号路径**：grep `card_clicked.connect` 和 `drag_updated.connect` 在 `ui_controller.gd` 中的连接点，确认 `play_card` emit 的信号连接到 `_on_ui_card_clicked`（非拖拽），而拖拽信号连接到 `_on_card_drag_updated`。

## Faster Next Time

- **复现拖拽相关 bug 失败时，检查是否用了 play_card 而非 play_to_target**：若 bug 在 hover/高亮路径，`play_card` 永远不触发。第一反应是切换到 `play_to_target`，而非怀疑 bug 定位错误。
- **静态分析 bug 位置时同步确定测试命令**：定位 bug 到 `_on_card_drag_updated` / `_update_hover_highlight` 等拖拽回调时，立即标记"须用 play_to_target 测试"，避免用错命令白跑多轮。
- **grep 信号连接快速判断命令覆盖**：`play_card` emit `card_clicked` → grep `card_clicked.connect` 看连接到哪个处理函数 → 若非拖拽处理函数，则 `play_card` 不覆盖拖拽路径。
- **TestDriver 命令覆盖矩阵**：装载/选目标用 `play_card`+`select_enemy_dice`；拖拽/hover/高亮用 `play_to_target`；纯点击 UI 用 `click`；按钮文字动态变化用 `click`+`list_buttons`（见 `2026-11-02-testdriver-end-turn-hardcoded-button-text`）。

## Applicability Boundaries

- **适用**：bug 位于拖拽 hover/高亮/箭头更新逻辑（`_on_card_drag_updated`、`_update_hover_highlight`、`_get_target_at_position` 等），用 `play_card` + `select_enemy_dice` 无法触发。
- **适用**：TestDriver 的 `play_card` 通过 `card_clicked` 信号直达装载逻辑，不经过拖拽生命周期。
- **不适用**：bug 在装载/结算/状态机/伤害计算等非拖拽逻辑——此时 `play_card` + `select_enemy_dice` 覆盖正确，无需 `play_to_target`。
- **不适用**：TestDriver 的 `play_to_target` 实现也走 `card_clicked` 捷径（未真正模拟拖拽）——此时需扩展 TestDriver 或用真实鼠标事件模拟。
- **边界**：`play_to_target` 触发拖拽逻辑这部分基于代码路径推断，未在本次会话中运行验证。使用前应确认 `test_driver.gd` 中 `_cmd_play_to_target` 的实现确实设置 `is_dragging` 并调用拖拽回调。
- **项目特定**：信号连接（`card_clicked` → `_on_ui_card_clicked`、`drag_updated` → `_on_card_drag_updated`）因项目而异，但"便捷命令走信号捷径 vs 拖拽命令走全链路"的覆盖差异模式通用。

## Evidence or Examples

本项目（card，Godot 4.7.1）的信号路径分析证据：

**play_card 路径**（`test_driver.gd` 的 `_cmd_play_card` emit `card_clicked`）：
```
play_card → ui_controller.card_clicked.emit(card, null)
  → battle_controller._on_ui_card_clicked (card_clicked.connect at battle_controller.gd:124)
  → ui_controller.load_card_to_dice (battle_controller.gd:612)
```
不设置 `is_dragging`，不触发 `_on_card_drag_updated`。

**拖拽路径**（`ui_controller.gd` 的信号连接）：
```gdscript
# ui_controller.gd:435
card_node.drag_updated.connect(_on_card_drag_updated)

# ui_controller.gd:1505
func _on_card_drag_updated(card: CardData, current_pos: Vector2) -> void:
    if not is_dragging or drag_card_node == null:
        return  # is_dragging=false 时直接跳过
    if drag_arrow.is_visible:
        var hover_target = _get_target_at_position(current_pos)
        _update_hover_highlight(hover_target)  # bug 所在路径
```

**select_enemy_dice 路径**（直接 emit `gui_input`，不经过 `_on_card_drag_ended`）：
```
select_enemy_dice → enemy_dice_node.emit_signal("gui_input", event)
  → _set_dice_target (直接设置目标)
```
不触发 `_on_card_drag_ended` → `_get_target_at_position` 的拖拽结束路径。

**目标 bug 的触发路径**（`Invalid operands 'Object' and 'Dictionary'`，见 `2026-11-02-gdscript-object-dictionary-equality-type-mismatch`）：
```
_on_card_drag_updated → _get_target_at_position (返回 Dictionary) → _update_hover_highlight → enemy == hover_target (Object == Dictionary) → 报错
```
此路径仅在 `is_dragging=true` 时执行，`play_card` 不设置此标志，故用 `play_card` + `select_enemy_dice` 测试多轮战斗均未触发目标 bug。

**验证状态**：`play_card` 不触发拖拽逻辑——已通过代码路径分析确认。`play_to_target` 触发拖拽逻辑——基于命令名和预期行为推断，未在本次会话运行验证，使用前需确认 `test_driver.gd` 中 `_cmd_play_to_target` 的实现。