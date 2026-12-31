---
id: 2026-11-02-testdriver-click-args-target-nested-format
title: TestDriver click 命令参数必须用 args.target 嵌套字典格式，顶层 target 字段会得到 "button not found: " 空字符串错误
category: testing
nature: pitfall
created_at: 2026-11-02T17:04:56
updated_at: 2026-11-02T17:58:23
tags: [TestDriver, click, args, target, button-not-found, game-test-tool, json-format]
keywords: [TestDriver, click, args target, 嵌套字典, button not found, 空字符串, game_test_tool.py, 命令格式, 顶层字段, JSON 参数]
problem_patterns: [click-target-as-top-level-field, button-not-found-empty-string, args-dict-omitted]
source_sessions: [ses_e64b444caffe3yW3uG3i4Pou08]
project: card
severity: medium
quality_score: 82
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-11-02-testdriver-confirmation-dialog-operation
  - 2026-11-02-testdriver-play-card-vs-play-to-target-drag-coverage
  - 2026-10-31-godot-control-gui-input-signal-simulate-click
---

# TestDriver click 命令参数必须用 args.target 嵌套字典格式，顶层 target 字段会得到 "button not found: " 空字符串错误

## Scenario

用 `game_test_tool.py`（socket/file 通信驱动 TestDriver autoload）做 Godot 游戏 UI 自动化测试时，最频繁的操作是 `click` 点击按钮。命令 JSON 的正确格式是 `{"cmd": "click", "args": {"target": "按钮文字"}}`——`target` 必须嵌套在 `args` 字典内。但调用方容易写成顶层字段 `{"cmd": "click", "target": "按钮文字"}`（漏掉 `args` 这一层），此时 TestDriver 不会报参数缺失，而是返回 `"button not found: "`（冒号后**空字符串**），因为 `_cmd_click` 用 `args.get("target", "")` 取值，`args` 为空字典时 target 默认为空串，按空串查找按钮自然 miss。

典型触发条件：
- 手写命令 JSON 时把 `target` 写到顶层而非 `args` 内。
- 从其他命令格式（如 `{"cmd": "ping"}` 无 args）类推，误以为 click 的 target 也是顶层字段。
- 未先读 `game_test_tool.py` 文档字符串或 `test_driver.gd` 的 `_cmd_click` 实现就调用。

## Key Signals

1. **`click` 返回 `{"success": false, "error": "button not found: "}`**：冒号后是**空字符串**（不是按钮名）。这是决定性信号——如果 target 传对了但按钮不存在，错误会是 `button not found: <实际传入的文字>`；空字符串说明 target 根本没传进 `_cmd_click`，即 `args` 字典里没有 `target` 键。
2. **`list_buttons` 能看到目标按钮**：同一时刻 `list_buttons` 返回的按钮列表中明确存在目标按钮（如 `{"text": "开始游戏"}`），证明按钮存在，问题出在 click 参数而非按钮缺失。
3. **`game_errors` 为空**：这不是引擎错误，是 TestDriver 参数解析层面的 miss，不产生 GDScript 错误日志。

误导线索：看到 "button not found" 容易以为是按钮还没出现（时序问题）去加 delay 重试，但重试多少次都无效，因为根因是参数格式。

## Essence

`game_test_tool.py` 的命令分发约定：所有需要参数的命令都把参数放在 `args` 嵌套字典里，`cmd` 和 `args` 是顶层平级键。`test_driver.gd` 的 `_execute_command(action, args)` 接收的 `args` 就是从顶层 `args` 字段取出的字典，各 `_cmd_xxx` 再用 `args.get("key", default)` 取具体参数。

| 写法 | 顶层结构 | `_cmd_click` 收到的 args | target 实际值 | 结果 |
|------|---------|------------------------|--------------|------|
| 正确 | `{"cmd":"click","args":{"target":"开始游戏"}}` | `{"target":"开始游戏"}` | `"开始游戏"` | 点击成功 |
| 错误 | `{"cmd":"click","target":"开始游戏"}` | `{}`（无 args 字段） | `""`（默认值） | `button not found: ` |
| 错误 | `{"cmd":"click","args":"开始游戏"}` | `"开始游戏"`（字符串非字典） | `args.get` 报错或空 | 失败 |

所有带参数的 TestDriver 命令都遵循同一约定：`select_dice`/`unload_dice` 用 `args.index`，`play_to_target` 用 `args.card_name`+`args.enemy_index`+`args.enemy_slot_index`，`screenshot` 用 `args.path`，`inspect` 用 `args.node_path`+`args.props`。漏掉 `args` 这一层是共性陷阱。

## Approach

1. **确认正确格式**：读 `game_test_tool.py` 文件头文档字符串（第 12-20 行明确给出 `{"cmd": "click", "args": {"target": "开始游戏"}, "delay": 0.5}` 示例），或读 `test_driver.gd` 的 `_execute_command`（:135）看 `args` 如何从顶层取出传入 `_cmd_xxx`。
2. **写命令时强制 args 嵌套**：任何带参数的命令都写成 `{"cmd": "<cmd>", "args": {<参数键值对>}, "delay": <可选>}`，绝不把参数键放到顶层。
3. **看到 `button not found: `（冒号后空串）立即检查 args 层级**：不要重试、不要加 delay，直接核对命令 JSON 的 `args` 字段是否存在且 `target` 在 `args` 内。
4. **批量命令同样遵守**：`{"commands": [{"cmd": "click", "args": {"target": "X"}, "delay": 1.0}, ...]}`，每个命令元素内部仍是 `cmd`+`args` 平级。

## Faster Next Time

- **`button not found: ` 冒号后空字符串 = target 没传进 args**，不是按钮不存在也不是时序问题。看到空串直接查参数层级，不要重试。
- **`button not found: <非空文字>` 才是按钮真的不存在**（可能未渲染、文字不匹配、在子场景里），这时才考虑 delay/list_buttons 排查。
- **先读 `game_test_tool.py` 文档字符串再调用**：文件头 30 行已给出完整输入格式示例，可避免所有参数层级错误。
- **所有 TestDriver 命令参数都在 `args` 内**：记住这一条约定即可覆盖 click/select_dice/unload_dice/play_to_target/screenshot/inspect 等全部带参命令。

## Applicability Boundaries

- **适用**：用 `game_test_tool.py`（socket 或文件通信）调用 TestDriver autoload 的所有带参数命令。
- **适用**：直接构造命令 JSON 发送给 TestDriver 的任何场景（不限 click）。
- **不适用**：无参数命令（`ping`/`get_state`/`list_buttons`/`hand_info`/`get_errors`），这些命令不需要 `args` 字段，写了也无害但不写不会出错。
- **边界**：依赖 `test_driver.gd` 的 `_execute_command(action, args)` 签名约定。若未来 TestDriver 重构为直接从顶层字典取参数，此陷阱消失；但当前实现（:98 `var result: Dictionary = await _execute_command(action, args)`，args 从顶层取出）下此约定稳定。

## Evidence or Examples

本项目（card，Godot 4.7.1）实际触发：

**错误写法**（顶层 target，args 缺失）：
```json
{"commands":[{"cmd":"click","target":"开始游戏"},{"cmd":"list_buttons"}]}
```
返回：
```json
{"errors":[{"cmd":"click","error":"button not found: "}],
 "results":[{"cmd":"click","data":null,"error":"button not found: ","success":false},
            {"cmd":"list_buttons","data":[{"text":"开始游戏"},...],"success":true}]}
```
`list_buttons` 证明"开始游戏"按钮存在，click 的 `button not found: ` 冒号后空串确认是参数未传入而非按钮缺失。

**正确写法**（target 嵌套在 args 内）：
```json
{"commands":[{"cmd":"click","args":{"target":"开始游戏"},"delay":3.0},{"cmd":"list_buttons"}]}
```
返回：
```json
{"results":[{"cmd":"click","data":"clicked: 开始游戏","success":true},...]}
```

**实现证据**（`test_driver.gd`）：
- `_execute_socket_batch`（:98）：`var result: Dictionary = await _execute_command(action, args)`，`args` 从每个命令元素的 `"args"` 字段取出（若该字段缺失则为空字典 `{}`）。
- `_cmd_click`（:372 附近）：`var target: String = args.get("target", "")` → args 为 `{}` 时 target 为空串 → `_find_button_by_text("")` 遍历所有 Button 的 `.text` 与空串比较，全部不等 → 返回 `button not found: ` + 空串。

**文档证据**（`game_test_tool.py` 第 12-15 行）：
```python
{
  "commands": [
    {"cmd": "click", "args": {"target": "开始游戏"}, "delay": 0.5},
    {"cmd": "get_state"}
  ],
```