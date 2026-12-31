---
id: 2026-11-02-testdriver-get-errors-empty-read-godot-log
title: TestDriver 的 get_errors 命令始终返回空——_error_log 未被 append 填充，须改读 Godot file logging 获取错误堆栈
category: testing
nature: pitfall
created_at: 2026-11-02T15:56:52
updated_at: 2026-11-02T15:56:52
tags: [TestDriver, get_errors, error-log, godot-file-logging, runtime-error, command-pitfall, error-capture]
keywords: [TestDriver, get_errors, _error_log, error log empty, godot.log, file logging, app_userdata, runtime error, 错误堆栈, 错误捕获, append, clear, duplicate, stdout, SCRIPT ERROR]
problem_patterns: [testdriver-error-log-never-appended, get-errors-returns-empty-while-errors-exist, error-capture-mechanism-incomplete]
source_sessions: [ses_e64d11bd6ffeok7kCKt5RdjrKm]
project: card
severity: high
quality_score: 86
hit_count: 1
last_hit_at: 2026-11-02T21:32:03
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-11-02-testdriver-end-turn-hardcoded-button-text
  - 2026-11-02-gdscript-object-dictionary-equality-type-mismatch
  - 2026-11-02-autoload-missing-silent-callback-dump-tree-diagnosis
---

# TestDriver 的 get_errors 命令始终返回空——_error_log 未被 append 填充，须改读 Godot file logging 获取错误堆栈

## Scenario

用 TestDriver 做游戏自动化测试时，预期通过 `get_errors` 命令获取运行时错误（如 `Invalid operands`、`SCRIPT ERROR`、异常堆栈）来定位 bug。但 `get_errors` 始终返回空数组 `{"errors": [], "game_errors": []}`，即使游戏实际已报错（行为异常、日志有 ERROR 行）。测试者误以为无错误，或反复检查命令用法，实际是 TestDriver 的错误捕获机制未实现 append 逻辑。

典型触发条件：
- 游戏运行时发生 GDScript 错误（类型不匹配、空引用、API 误用等），错误打印到 stdout/日志。
- 测试者调用 `get_errors` 期望捕获这些错误。
- TestDriver 的 `_error_log` 数组只有 `clear()` 和 `duplicate()` 操作，从未 `append()`。

## Key Signals

1. **`get_errors` 返回 `{"errors": [], "game_errors": []}` 但游戏行为异常**：命令成功执行（非通信失败），但错误数组为空。若游戏明显异常（状态不推进、HP 不变、场景卡住），却无错误报告，这是决定性信号。
2. **Godot 日志文件含 `ERROR:` 行和 `GDScript backtrace`**：日志路径 `%APPDATA%\Godot\app_userdata\<project>\logs\godot.log`（Windows）有完整错误堆栈，证明错误确实发生，只是 `get_errors` 没捕获。
3. **源码中 `_error_log` 无 append 调用**：阅读 `test_driver.gd` 发现 `var _error_log: Array = []`，但全文件只有 `_error_log.clear()` 和 `_error_log.duplicate()`，无 `_error_log.append(...)`——错误从未被写入此数组。

## Essence

TestDriver 设计了 `_error_log` 数组和 `get_errors` 命令意图捕获运行时错误，但**错误写入逻辑未实现**。`_error_log` 在生命周期中只有清空和复制操作，没有任何代码将 GDScript 错误（`push_error`、`print` 到 stderr、引擎内部 ERROR）追加到该数组。因此 `get_errors` 返回的始终是空数组的副本。

**错误实际去向**：Godot 引擎将运行时错误写入 file logging 系统（`logs/godot.log`），同时打印到 stdout（console 模式）。TestDriver 的 socket 通信层不拦截这些输出，错误对 `get_errors` 不可见。

**与通信失败区别**：若 socket 连接失败，`game_test_tool.py` 返回 `{"success": false, "error": "无法连接游戏..."}`。而 `get_errors` 返回空是**通信成功但数据源为空**——`{"success": true, "results": [{"cmd": "get_errors", "data": [], "success": true}]}`，两者症状不同。

## Approach

1. **`get_errors` 返回空但游戏异常时，立即转读 Godot 日志文件**：
   - Windows 路径：`C:\Users\<user>\AppData\Roaming\Godot\app_userdata\<project>\logs\godot.log`
   - 用 Read 工具或 `tail` 读取最新日志，搜索 `ERROR:`、`SCRIPT ERROR`、`GDScript backtrace`、目标错误消息。
2. **确认日志文件是当前会话产生**：检查文件修改时间，或读日志首行 `Godot Engine v...` 确认是当前启动的实例。多个 Godot 实例可能产生多个日志（如 `godot2026-11-02T14.56.59.log`），选最新的。
3. **从日志提取完整堆栈**：`GDScript backtrace (most recent call first):` 后跟 `[0] <func> (res://path/to/script.gd:LINE)` 调用链，这是定位错误位置的关键。
4. **若需区分本次操作的错误与历史错误**：记录操作前日志行数，操作后从该行起读取新增内容。或在操作前清空日志（删除 `godot.log`，Godot 会新建）。
5. **验证 TestDriver 的 _error_log 是否已修复**：若后续修复了 append 逻辑，可恢复使用 `get_errors`。检查方法：grep `_error_log.append` in `test_driver.gd`，若无则仍需读日志。

## Faster Next Time

- **`get_errors` 返回空 + 游戏行为异常 = 读日志，不要怀疑命令用法**：这是 TestDriver 已知限制，不是调用方式错误。直接转 Godot file logging，不要在 `get_errors` 的参数/调用方式上浪费时间。
- **测试启动时先记录日志位置/行数**：游戏启动后立即确认 `godot.log` 路径和当前行数，后续操作后只需读新增部分，避免历史错误干扰。
- **grep `_error_log.append` 快速判断 get_errors 是否可用**：若 TestDriver 源码中无 append 调用，`get_errors` 必然为空，直接用日志方案。
- **错误堆栈在日志的 `GDScript backtrace` 段**：搜索 `backtrace` 比搜索 `ERROR` 更精准，因为 `ERROR:` 行可能包含无害的引擎警告（如 socket `!is_open()` 轮询警告）。

## Applicability Boundaries

- **适用**：TestDriver 的 `get_errors` 命令返回空但游戏实际有运行时错误的场景。
- **适用**：TestDriver 源码中 `_error_log` 无 append 逻辑的项目（需 grep 确认）。
- **不适用**：TestDriver 已修复 append 逻辑的项目——此时 `get_errors` 应正常返回错误。
- **不适用**：通信层失败（socket 连接被拒/超时）——此时 `game_test_tool.py` 返回 `success: false`，需排查通信而非错误捕获。
- **边界**：日志路径因平台而异（Windows `%APPDATA%\Godot\...`，Linux `~/.local/share/godot/...`，macOS `~/Library/Application Support/Godot/...`），但"get_errors 不可靠时读 file logging"的模式通用。
- **边界**：Godot 日志可能包含大量无害警告（如 socket 轮询 `!is_open()`），需按错误消息/堆栈过滤，不能全盘当作 bug 证据。

## Evidence or Examples

本项目（card，Godot 4.7.1，TestDriver socket 端口 9876）的实际证据：

**get_errors 返回空**——战斗结算后获取错误：
```json
{"cmd": "get_errors"} → {"data": [], "success": true}
```
完整响应 `{"errors": [], "game_errors": [], "success": true}`，但战斗中敌人 HP 未按预期变化（玩家伤害未生效），行为异常。

**Godot 日志含错误堆栈**（`C:\Users\zjm\AppData\Roaming\Godot\app_userdata\card\logs\godot.log`）：
```
ERROR: Condition "!is_open()" is true. Returning: -1
   at: get_available_bytes (drivers/windows/net_socket_winsock.cpp:561)
   GDScript backtrace (most recent call first):
       [0] _poll_socket (res://scripts/test/test_driver.gd:62)
       [1] _process (res://scripts/test/test_driver.gd:42)
```
日志有 ERROR 行和 backtrace，证明错误发生且可获取堆栈，`get_errors` 未捕获。

**源码证据**（`scripts/test/test_driver.gd`）：
```gdscript
var _error_log: Array = []  # 声明
# 全文件中 _error_log 的操作只有：
# _error_log.clear()    — 清空
# _error_log.duplicate() — 复制（get_errors 返回此副本）
# 无 _error_log.append(...) 调用
```
`get_errors` 命令实现返回 `_error_log.duplicate()`，但因无 append，始终返回空数组副本。

**日志目录结构**（`logs/` 下多个日志文件）：
```
logs/godot.log                           # 当前会话日志（最新）
logs/godot2026-11-02T14.51.18.log        # 历史会话日志
logs/godot2026-11-02T14.56.59.log        # 历史会话日志
```
读 `godot.log`（无时间戳后缀）获取当前会话日志，或按修改时间选最新。