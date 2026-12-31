---
id: 2026-11-02-testdriver-end-turn-hardcoded-button-text
title: TestDriver 的 end_turn 便捷命令硬编码"结束回合"按钮文字——遇动态文字按钮失败须改用 click + list_buttons
category: testing
nature: pitfall
created_at: 2026-11-02T02:29:16
updated_at: 2026-11-02T02:39:53
tags: [TestDriver, end_turn, button-text, dynamic-button, battle-ui, command-pitfall]
keywords: [TestDriver, end_turn, end turn button not found, 结束回合, 回合开始, 回合准备, EndTurnButton, _cmd_end_turn, _find_button_by_text, 硬编码按钮文字, 动态按钮文字, 便捷命令失败, click 替代 end_turn]
problem_patterns: [testdriver-convenience-command-hardcodes-ui-text, dynamic-button-text-mismatches-convenience-command, end-turn-fails-but-button-exists]
source_sessions: [ses_e67aba388ffe6lD2Vwd4Q55vs7]
project: card
severity: medium
quality_score: 85
utility_score: 80
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-30-godot-battle-endturn-button-reuse-state-dispatch
  - 2026-11-01-autonomous-battle-play-card-operation-pitfalls
  - 2026-11-02-testdriver-confirmation-dialog-operation
---

# TestDriver 的 end_turn 便捷命令硬编码"结束回合"按钮文字——遇动态文字按钮失败须改用 click + list_buttons

## Scenario

用 TestDriver 做战斗自动化测试时，调用内置的 `end_turn` 便捷命令结束回合，命令返回 `{"error": "end turn button not found"}` 失败。但 `list_buttons` 显示 `EndTurnButton` 节点明明存在，只是按钮文字不是"结束回合"而是"回合开始"或"回合准备"。测试者误以为按钮缺失或战斗状态不对，反复检查战斗场景，实际是 TestDriver 便捷命令与游戏动态按钮文字耦合导致的硬编码缺陷。

典型触发条件：
- 游戏采用"单一按钮节点 + 动态文字 + 状态分发"模式（见 `2026-10-30-godot-battle-endturn-button-reuse-state-dispatch`），同一按钮在不同战斗阶段文字不同。
- TestDriver 为该按钮提供了便捷命令（如 `end_turn`），但命令内部硬编码了某一个阶段的按钮文字。
- 测试时战斗处于文字不匹配的阶段。

## Key Signals

1. **`end_turn` 返回 `{"success": false, "error": "end turn button not found"}`**：命令失败，但错误信息只说"找不到按钮"，不提示实际按钮文字是什么。
2. **`list_buttons` 显示 EndTurnButton 存在且 `text` 非"结束回合"**：如 `{"path": "/root/BattleScene/EndTurnButton", "text": "回合开始"}`。按钮节点在，文字不同——这是决定性证据。
3. **`click "回合开始"` 成功**：用通用 `click` 命令配合实际文字能正常触发按钮，证明按钮功能正常，问题在 `end_turn` 命令的查找逻辑。

## Essence

TestDriver 的 `_cmd_end_turn()`（`test_driver.gd:549`）实现：
```gdscript
var btn := _find_button_by_text(s, "结束回合")  # 硬编码文字
if btn:
    btn.emit_signal("pressed")
    return {"success": true, "data": "end turn"}
return {"success": false, "error": "end turn button not found"}
```

硬编码 `"结束回合"` 作为查找键。但游戏采用按钮复用模式，`EndTurnButton` 的文字由 `ui_controller.show_end_turn_button(text, enabled)` 按战斗状态动态设置：
- `TURN_PREPARE` → "回合准备"
- `PLAYER_SELECT` → "回合开始"
- `RESOLVING` → "回合开始"（disabled）

便捷命令只匹配"结束回合"（旧流程文字），与新流程的动态文字不兼容，`_find_button_by_text` 必然 miss。

**通用问题**：TestDriver 的便捷命令若硬编码 UI 文字，会与动态文字 UI 耦合。UI 文字一变（国际化、状态切换、文案调整），便捷命令即失效，但通用 `click` 命令（按当前实际文字匹配）不受影响。

## Approach

1. **`end_turn` 失败时，先 `list_buttons` 查 EndTurnButton 实际文字**：
   ```json
   {"cmd": "list_buttons"}
   ```
   在输出中找 `EndTurnButton`（或路径含 `EndTurn`）的项，读取其 `text`。
2. **改用 `click` 命令配合实际文字**：
   ```json
   {"cmd": "click", "args": {"target": "回合开始"}}
   ```
   `click` 走 `_find_button_by_text` 按当前文字匹配，`emit "pressed"` 触发状态分发，与玩家手动点击等价。
3. **或直接用预期阶段文字**：已知战斗阶段时直接 `click "回合准备"`（TURN_PREPARE 阶段）或 `click "回合开始"`（PLAYER_SELECT 阶段），无需先 list_buttons。
4. **结算后验证**：`click` 后 `wait 2.0` 等结算动画，`get_state` 确认 `battle_state` 已推进（如回到 `TURN_PREPARE` 进入下一回合）。

## Faster Next Time

- **`end_turn` 报 "end turn button not found" 时，第一反应是 `list_buttons` 看按钮实际文字**，而不是怀疑战斗状态或按钮节点缺失。EndTurnButton 节点通常始终存在，只是文字变了。
- **通用 `click` 比便捷命令更可靠**：`click` 按当前 UI 文字匹配，适配动态文字；便捷命令硬编码文字，易与 UI 耦合失效。遇到便捷命令失败，优先尝试 `click` + `list_buttons` 确认文字。
- **新增/修改动态文字按钮时，检查 TestDriver 是否有对应便捷命令**：若有（如 `end_turn`），确认命令的硬编码文字是否需同步更新，或在命令实现中改用按节点名/路径查找而非按文字查找。
- **TestDriver 便捷命令设计原则**：便捷命令应按**节点名/路径**查找按钮（如 `get_node("EndTurnButton")`），而非按**显示文字**查找（`_find_button_by_text("结束回合")`）。文字是易变的 UI 层，节点名是稳定的结构层。

## Applicability Boundaries

- **适用**：TestDriver 的便捷命令（`end_turn` 等）因硬编码 UI 文字而失败，但按钮节点实际存在的场景。
- **适用**：游戏 UI 采用按钮文字动态变化（状态分发、国际化、A/B 文案）的设计。
- **不适用**：按钮文字固定不变的场景——此时便捷命令的硬编码文字与实际一致，不会失败。
- **不适用**：按钮节点本身不存在（如场景未加载、节点名不同）——此时 `list_buttons` 也看不到该按钮，需排查场景/节点问题而非文字问题。
- **边界**：本经验针对 TestDriver 的 `end_turn` 命令；其他便捷命令（如 `select_dice`/`play_card`/`select_enemy_dice`）若也硬编码 UI 文字，同样适用此模式。若便捷命令按节点名/路径查找，则不受文字变化影响。
- **项目特定**：按钮文字映射（TURN_PREPARE→"回合准备"、PLAYER_SELECT→"回合开始"）因项目而异，但"便捷命令硬编码文字 vs 通用 click 按实际文字"的规避模式通用。

## Evidence or Examples

本项目（card，Godot 4.7.1）战斗结算的实际操作：

**end_turn 失败**——PLAYER_SELECT 阶段点击 `end_turn` 想结算：
```json
{"cmd":"end_turn"} → {"success":false,"error":"end turn button not found"}
```

**list_buttons 显示按钮存在但文字不同**：
```json
{"cmd":"list_buttons"} → {"data":[
  {"path":"/root/BattleScene/EndTurnButton","text":"回合开始"},
  {"path":"/root/BattleScene/ExitButton","text":"退出"},
  {"path":"/root/BattleScene/RelicButton","text":"遗物"}
]}
```
`EndTurnButton` 存在，`text: "回合开始"`（非"结束回合"）。

**改用 click 成功**：
```json
{"cmd":"click","args":{"target":"回合开始"}} → {"success":true,"data":"clicked: 回合开始"}
{"cmd":"wait","args":{"time":2.0}}
{"cmd":"get_state"} → {"data":{"battle_state":"TURN_PREPARE", ...}}
```
结算完成，进入下一回合 TURN_PREPARE。

**TestDriver 实现证据**（`test_driver.gd:549`）：
```gdscript
func _cmd_end_turn() -> Dictionary:
    var s := _find_battle_scene()
    if s == null:
        return {"success": false, "error": "not in battle"}
    var bc = s.get("battle_controller")
    if bc == null or bc.ui_controller == null:
        return {"success": false, "error": "no ui_controller"}
    var btn := _find_button_by_text(s, "结束回合")  # 硬编码"结束回合"
    if btn:
        btn.emit_signal("pressed")
        return {"success": true, "data": "end turn"}
    return {"success": false, "error": "end turn button not found"}
```
硬编码 `"结束回合"`，与 `2026-10-30-godot-battle-endturn-button-reuse-state-dispatch` 的动态文字（"回合准备"/"回合开始"）不匹配。