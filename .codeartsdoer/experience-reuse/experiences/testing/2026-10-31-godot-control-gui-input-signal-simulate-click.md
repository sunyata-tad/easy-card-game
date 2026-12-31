---
id: 2026-10-31-godot-control-gui-input-signal-simulate-click
title: Control 节点点击模拟需 emit gui_input 信号
category: testing
nature: pitfall
created_at: 2026-10-31T04:41:08
updated_at: 2026-10-31T04:45:38
tags: [godot, control, gui_input, signal, test-automation, click]
keywords: [Control node, gui_input signal, InputEventMouseButton, emit_signal, simulate click, non-Button node, pressed signal, dice select, MOUSE_BUTTON_LEFT]
problem_patterns: [non-button-click-simulation, wrong-signal-emitted, control-has-no-pressed-signal]
source_sessions: [ses_e71841063ffehPqnn5MSw9WXEW]
project: card
severity: medium
quality_score: 85
utility_score: 86
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences: [2026-10-31-file-communication-test-driver-replace-image-recognition]
---

# Control 节点点击模拟需 emit gui_input 信号

## Scenario

在 Godot 测试驱动中模拟点击 Control 节点（如骰子、卡牌）时，直觉做法是 `node.emit_signal("pressed")`。但 Control 节点没有 `pressed` 信号（那是 Button 的信号）。Control 通过 `gui_input` 信号接收鼠标事件，内部代码判断 `event is InputEventMouseButton and event.pressed` 来处理点击。

## Key Signals

1. **失败信号**：`emit_signal("pressed")` 后，`active_dice` 状态未变化（仍为 -1），点击未生效。
2. **代码检查**：grep 发现骰子点击处理在 `_on_dice_input(event, ...)` 中，通过 `dice.gui_input.connect(...)` 连接。
3. **关键判断**：`if not (event is InputEventMouseButton and event.pressed): return`，必须传入 `InputEventMouseButton` 实例。

## Essence

**根因**：Control 节点的点击处理机制与 Button 不同。Button 有 `pressed` 信号，Control 没有。Control 通过 `gui_input` 信号接收所有 GUI 输入事件（鼠标、键盘），由连接的回调函数自行判断事件类型和处理逻辑。

**本质**：模拟 Control 点击 = 构造 `InputEventMouseButton` + 设置 `pressed=true` + 设置 `button_index` + `emit_signal("gui_input", event)`。

## Approach

```gdscript
func _cmd_select_dice(args: Dictionary) -> Dictionary:
    var index: int = args.get("index", 0)
    # ... 获取 dice 节点 ...
    var ev := InputEventMouseButton.new()
    ev.pressed = true
    ev.button_index = MOUSE_BUTTON_LEFT
    dice.emit_signal("gui_input", ev)
    return {"success": true, "data": "selected dice %d" % index}
```

**步骤**：
1. 确认目标节点的点击处理机制：grep `gui_input.connect` 或 `pressed.connect`。
2. 如果是 `gui_input`：构造 `InputEventMouseButton`，设置 `pressed=true` 和 `button_index`，emit `gui_input` 信号。
3. 如果是 Button 的 `pressed`：直接 `emit_signal("pressed")`。
4. 验证：emit 后检查状态是否变化（如 `active_dice` 从 -1 变为指定索引）。

## Faster Next Time

- **检查清单**：模拟点击前，grep 确认节点是 Button（有 pressed 信号）还是 Control（用 gui_input）。
- **通用模式**：Control 节点点击模拟模板：`InputEventMouseButton.new() → pressed=true → button_index=MOUSE_BUTTON_LEFT → emit_signal("gui_input", ev)`。
- **右键模拟**：`button_index = MOUSE_BUTTON_RIGHT`，用于卸载/取消等右键操作。
- **验证**：emit 后立即 `get_state` 检查预期状态变化，确认点击生效。

## Applicability Boundaries

- **适用**：Godot 4 中 Control 节点（非 Button）的点击模拟，如骰子、卡牌、自定义可点击区域。
- **适用**：测试驱动/自动化测试需要触发 Control 点击事件的场景。
- **不适用**：Button 节点（直接用 `pressed` 信号）。
- **不适用**：需要真实鼠标位置的场景（`InputEventMouseButton` 不含位置信息，如回调依赖 `event.global_position` 则需额外设置）。
- **注意**：部分回调可能检查 `event.is_released()` 或双击，需根据实际代码调整事件属性。

## Evidence or Examples

- **项目实例**：`scripts/test/test_driver.gd` 的 `_cmd_select_dice` 方法。
- **失败做法**：`dice.emit_signal("pressed")` — Control 无此信号，静默无效。
- **成功做法**：构造 `InputEventMouseButton` + emit `gui_input`。
- **上游处理**：`scripts/battle/ui_controller.gd:663` `dice.gui_input.connect(_on_dice_input.bind(index, is_enemy, enemy_idx))`，`:676` `if not (event is InputEventMouseButton and event.pressed): return`。
- **验证**：emit 后 `active_dice` 从 -1 变为 0，点击生效。