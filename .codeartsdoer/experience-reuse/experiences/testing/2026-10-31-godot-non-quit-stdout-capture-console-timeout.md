---
id: 2026-10-31-godot-non-quit-stdout-capture-console-timeout
title: Godot 不退出模式下用 console 版加 timeout 加重定向捕获 stdout
category: testing
nature: technique
created_at: 2026-10-31T01:17:25
updated_at: 2026-10-31T01:28:44
tags: [godot, stdout-capture, non-quit, console-binary, timeout]
keywords: [godot console, stdout redirect, non-quit mode, timeout, print capture, test verification, window keep alive, godot headless alternative]
problem_patterns: [need-stdout-and-visual-inspection-simultaneously, quit-flag-closes-window-too-fast]
source_sessions: [ses_e72360345ffeOFLWBhdbU2HfTl]
project: card
severity: medium
quality_score: 85
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-30-godot-headless-regression-test-timeout
---

# Godot 不退出模式下用 console 版加 timeout 加重定向捕获 stdout

## Scenario

在 Godot 游戏开发中，需要运行测试脚本验证逻辑正确性，同时保留游戏窗口进行视觉检查。使用 `-q`（quit）标志会立即关闭窗口，无法观察结果；不使用 `-q` 则游戏持续运行，stdout 输出在某些环境下无法可靠捕获。

## Key Signals

1. 使用 `godot -q -- script.gd` 时窗口一闪而过，无法视觉确认。
2. 使用 `godot -- script.gd` 时窗口保持打开，但 print 输出混在编辑器日志中或无法重定向。
3. PowerShell/bash 变量在内联执行时被"吃掉"，导致重定向失败。

## Essence

使用 **console 版 Godot 二进制**（非编辑器版）配合 **timeout** 控制运行时长和 **stdout 重定向** 捕获输出，可以同时实现：窗口保持打开供视觉检查 + print 输出被可靠捕获到文件。关键在于用 console 版而非编辑器版，避免编辑器日志干扰。

## Approach

1. **定位 console 版 Godot**：使用 Godot 的 console 二进制（Windows 上通常为 `Godot_v4.x-stable_win64_console.exe`），而非默认的编辑器版。
2. **编写不退出的测试脚本**：测试脚本末尾不调用 `get_tree().quit()`，让窗口保持打开。
3. **用 timeout 控制运行时长**：`timeout N godot_console -- path/to/script.gd > output.txt 2>&1`，N 秒后自动终止进程。
4. **双轨验证**：同时读取 `output.txt` 验证 print 输出，并在窗口中视觉确认渲染结果。
5. **PowerShell 变量绕过**：在 bash 内联调用 PowerShell 时，用单引号包裹 `-Command` 参数，防止 bash 层展开 `$` 变量。

## Faster Next Time

- 保留一个可复用的命令模板：`timeout 30 /path/to/godot_console -- script.gd > /tmp/output.txt 2>&1`
- 测试脚本中用 `print("[TEST] ...")` 前缀标记测试输出，便于从 stdout 中过滤。
- 若只需验证逻辑不需视觉确认，优先用 headless 模式（`--headless`），更快更可靠。
- console 版 Godot 的 stdout 是真正的标准输出，可被重定向；编辑器版的输出走内部日志面板，不可重定向。

## Applicability Boundaries

- **适用**：Godot 4 项目（Windows 平台）；需要同时验证逻辑输出和视觉结果的场景；测试脚本不需要用户交互的场景。
- **不适用**：纯逻辑测试（用 headless 模式更高效）；需要用户手动交互的测试；非 Windows 平台（需调整 console 二进制名称）。
- **版本约束**：Godot 4.x 的 console 二进制命名可能因版本不同而变化，需确认实际文件名。

## Evidence or Examples

- 在 card 项目战斗 UI 布局验证中，使用 console 版 Godot 运行布局检查脚本，通过 timeout 控制运行 30 秒，stdout 重定向到文件验证 print 输出的布局坐标，同时窗口保持打开供视觉确认。
- PowerShell 变量在 bash 内联被吃掉的问题：`powershell -Command "$variable"` 中的 `$variable` 被 bash 展开为空，需改用 `powershell -Command '$variable'`（单引号）。
- 会话 ID：ses_e72360345ffeOFLWBhdbU2HfTl