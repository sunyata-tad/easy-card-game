---
id: 2026-11-02-testdriver-confirmation-dialog-operation
title: TestDriver 操作 Godot 原生 ConfirmationDialog 的用法——list_buttons 识别 type=dialog，click 匹配 ok_button_text 触发 confirmed 信号
category: testing
nature: technique
created_at: 2026-11-02T02:29:16
updated_at: 2026-11-02T02:39:53
tags: [TestDriver, ConfirmationDialog, godot, ui-automation, dialog, ok_button_text]
keywords: [TestDriver, ConfirmationDialog, AcceptDialog, ok_button_text, confirmed signal, list_buttons type dialog, click dialog, emit confirmed, 原生对话框, 覆盖存档确认, button not found 确认]
problem_patterns: [confirmation-dialog-not-clickable-as-normal-button, click-确认-button-not-found, list-buttons-misses-native-dialog-without-type-tag]
source_sessions: [ses_e67aba388ffe6lD2Vwd4Q55vs7]
project: card
severity: medium
quality_score: 88
utility_score: 85
hit_count: 1
last_hit_at: 2026-11-02T21:32:03
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-11-02-autoload-missing-silent-callback-dump-tree-diagnosis
  - 2026-10-31-file-communication-test-driver
  - 2026-10-31-file-communication-test-driver-replace-image-recognition
---

# TestDriver 操作 Godot 原生 ConfirmationDialog 的用法——list_buttons 识别 type=dialog，click 匹配 ok_button_text 触发 confirmed 信号

## Scenario

用 TestDriver（socket/file 通信驱动）做 Godot 游戏 UI 自动化测试时，游戏流程会弹出原生 `ConfirmationDialog` / `AcceptDialog`（如"新游戏覆盖旧存档确认"、"退出确认"、"重置确认"）。测试者需要程序化点击对话框的"确认/取消"按钮以推进流程。但原生对话框不是普通 `Button` 节点，用普通按钮的查找与点击方式会失败：要么 `list_buttons` 看不到，要么 `click "确认"` 报 "button not found"。需要一个可靠的原生对话框操作方法。

典型触发条件：
- 游戏用 `ConfirmationDialog.new()` 动态创建对话框（非 .tscn 预放置）。
- 对话框 `ok_button_text` 被自定义为中文（如"确认"而非默认"OK"）。
- 测试流程需穿过对话框才能到达目标场景。

## Key Signals

1. **`click "确认"` 报 `button not found: 确认`**：TestDriver 的 `_cmd_click` 先按 `Button` 节点的 `text` 属性查找，原生对话框的确认按钮不是 `Button` 类型（是对话框内部按钮），普通查找 miss。
2. **`list_buttons` 输出含 `type: "dialog"` 项**：TestDriver 的 `_collect_buttons` 递归到 `ConfirmationDialog` 节点时，输出 `{"text": <ok_button_text>, "path": <对话框路径>, "type": "dialog"}`。`type: "dialog"` 是识别原生对话框的决定性标记（普通 Button 无此字段）。
3. **`get_state` 的 `scene_children` 出现 `@ConfirmationDialog@N`**：动态创建的对话框节点名带 `@` 前缀和实例编号（如 `@ConfirmationDialog@12`），出现在当前场景的子节点列表中，确认对话框已弹出。

误导线索：截图看不到对话框（对话框是 `Window` 子层，某些截图时机可能未渲染）；`game_errors` 为空（对话框未点击不报错）。

## Essence

TestDriver 对原生对话框有**专门的双路处理**，与普通 Button 的关键区别：

| 操作 | 普通 Button | ConfirmationDialog/AcceptDialog |
|------|------------|--------------------------------|
| `list_buttons` 输出 | `{text, path}` | `{text: ok_button_text, path, type: "dialog"}` |
| `click` 查找键 | `Button.text` | `ok_button_text`（对话框属性，非内部按钮 text） |
| `click` 触发信号 | `emit_signal("pressed")` | `emit_signal("confirmed")` |

`_cmd_click` 的查找顺序（`test_driver.gd:372`）：
1. 先按 `Button.text` 在 current_scene 和 root 找普通按钮 → 找到则 `emit "pressed"`。
2. 找不到普通按钮 → fallback 用 `_find_dialog_by_ok_text` 按 `ConfirmationDialog.ok_button_text` 匹配 → 找到则 `emit "confirmed"`。

因此**用 `ok_button_text` 的文字作为 `click` 的 target 即可触发对话框确认**，无需知道对话框节点路径，无需区分是 ConfirmationDialog 还是 AcceptDialog。`confirmed` 信号会触发对话框绑定的 `confirmed` 回调（如 `_start_new_game`）。

## Approach

1. **触发对话框**：`click "<触发按钮>"`（如"开始游戏"），对话框弹出。
2. **确认对话框类型与确认文字**：
   ```json
   {"cmd": "list_buttons"}
   ```
   在输出中找 `"type": "dialog"` 项，读取其 `text` 字段（即 `ok_button_text`）。若无 `type: "dialog"` 项，说明对话框未弹出或不是原生对话框（可能是自定义 Control+Button 弹窗，按普通按钮处理）。
3. **点击确认**：
   ```json
   {"cmd": "click", "args": {"target": "<ok_button_text>"}}
   ```
   TestDriver 会 fallback 到对话框匹配，`emit "confirmed"`。返回 `{"data": "confirmed dialog: <text>"}` 表示走的是对话框路径（区别于 `"clicked: <text>"`）。
4. **验证流程推进**：`get_state` 确认场景已切换或对话框已消失（`scene_children` 不再含 `@ConfirmationDialog@N`）。
5. **取消对话框**（如需）：原生 `ConfirmationDialog` 的取消按钮无专门 TestDriver 支持，可用 `press_key` 发送 `escape`，或 `inspect` 对话框节点后调用 `cancel`/`hide` 方法。

## Faster Next Time

- **看到 `list_buttons` 输出有 `type: "dialog"` 项，直接用其 `text` 做 `click` target**，不要尝试找对话框内部按钮节点路径。
- **`click` 返回 `"confirmed dialog: X"` vs `"clicked: X"`**：前者确认走的是对话框 `confirmed` 信号路径，后者是普通 Button `pressed`。若预期点对话框却返回 `clicked`，说明误匹配了同名普通按钮。
- **动态对话框节点名带 `@` 和实例编号**（`@ConfirmationDialog@12`），不要硬编码节点路径，用 `ok_button_text` 文字匹配。
- **`ok_button_text` 自定义为中文时**（如"确认"），`click` target 必须用该中文文字，不能用默认的"OK"。
- **对话框未弹出排查**：`get_state` 的 `scene_children` 出现 `@ConfirmationDialog@N` 即已弹出；若未出现，检查触发回调是否静默崩溃（见 `2026-11-02-autoload-missing-silent-callback-dump-tree-diagnosis`，autoload 缺失致回调 null 引用崩溃，对话框不会弹出）。

## Applicability Boundaries

- **适用**：用 TestDriver 自动化测试含 Godot 原生 `ConfirmationDialog` / `AcceptDialog` / `FileDialog` 等对话框的游戏；对话框由 `ConfirmationDialog.new()` 动态创建或 .tscn 预放置均可。
- **适用**：对话框 `ok_button_text` 被自定义为任意文字（中文/英文）。
- **不适用**：自定义弹窗（用 `Control` + 普通 `Button` 拼装的"确认框"）——这类弹窗的确认按钮是普通 `Button`，直接按 `Button.text` 点击即可，无 `type: "dialog"` 标记。
- **不适用**：需要点击对话框的**取消**按钮——TestDriver 的 `_find_dialog_by_ok_text` 只匹配 `ok_button_text`（确认按钮），取消按钮无专门支持，需用 `press_key escape` 或其他方式。
- **边界**：依赖 TestDriver 的 `_collect_buttons` 和 `_cmd_click` 实现包含对话框特殊处理分支。若 TestDriver 版本未实现此分支，`list_buttons` 不会输出 `type: "dialog"`，`click` 不会 fallback 到对话框匹配。

## Evidence or Examples

本项目（card，Godot 4.7.1）从主菜单开始新游戏的实际操作：

**触发对话框**——有存档时点击"开始游戏"弹出 ConfirmationDialog（`start.gd:107` 的 `_on_start_pressed` 检查 `SaveManager.has_save()`，调 `_show_new_game_confirmation` 创建对话框，`ok_button_text = "确认"`）：
```json
{"cmd":"click","args":{"target":"开始游戏"}} → {"success":true,"data":"clicked: 开始游戏"}
```

**list_buttons 识别对话框**：
```json
{"cmd":"list_buttons"} → {"data":[
  {"path":"/root/Control/MenuCenter/MenuBox/Button_start","text":"开始游戏"},
  ...
  {"path":"/root/Control/@ConfirmationDialog@12","text":"确认","type":"dialog"}
]}
```
`type: "dialog"` 标记 + `text: "确认"`（即 `ok_button_text`）。

**get_state 确认对话框已弹出**：
```json
{"cmd":"get_state"} → {"data":{"scene":"Control","scene_children":["Background","Overlay","MenuCenter","@ConfirmationDialog@12"]}}
```

**点击确认**——用 `ok_button_text` 文字做 target：
```json
{"cmd":"click","args":{"target":"确认"}} → {"success":true,"data":"confirmed dialog: 确认"}
```
返回 `"confirmed dialog: 确认"`（非 `"clicked: 确认"`），确认走的是对话框 `confirmed` 信号路径。随后 `get_state` 显示 `scene: "MapScreen"`，成功进入地图。

**TestDriver 实现证据**（`test_driver.gd`）：
- `_collect_buttons`（:283）：`if node is ConfirmationDialog: out.append({"text": node.ok_button_text, "path": str(node.get_path()), "type": "dialog"})`
- `_cmd_click`（:386）：普通 Button 查找失败后 `var dialog := _find_dialog_by_ok_text(...)`，找到则 `dialog.emit_signal("confirmed")`
- `_find_dialog_by_ok_text`（:394）：递归匹配 `ConfirmationDialog.ok_button_text == text`