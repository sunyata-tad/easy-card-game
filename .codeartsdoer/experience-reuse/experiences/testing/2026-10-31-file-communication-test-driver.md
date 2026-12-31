---
id: 2026-10-31-file-communication-test-driver
title: 文件通信测试驱动模式驱动游戏内部交互验证
category: testing
nature: technique
created_at: 2026-10-31T17:27:28
updated_at: 2026-10-31T17:27:28
tags: [test-driver, file-communication, godot, autoload, cli-testing]
keywords: [文件通信测试驱动, TestDriver autoload, JSON命令, user目录, Python客户端, click_and_capture, 游戏内部截图, 交互式CLI, 逐步操作]
problem_patterns: [无法外部驱动游戏内部交互, 截图验证UI布局, 实时逐步操作游戏]
source_sessions: [unknown]
project: card
severity: medium
quality_score: 84
hit_count: 1
last_hit_at: 2026-11-01T15:35:00
low_quality_hit_count: 0
tier: A
related_experiences: []
---

# 文件通信测试驱动模式驱动游戏内部交互验证

## Scenario

需要自动化测试游戏内部交互（点击按钮、推进战斗流程、截图验证UI布局），但游戏是GUI应用，无法用普通CLI直接驱动。headless模式无法渲染UI验证布局，普通截图需手动操作。需要一种方式让外部脚本驱动游戏内部执行并获取结果。

此场景常见于：游戏UI布局验证、战斗流程自动化测试、动画帧逐帧截图调试。

## Key Signals

1. **headless模式局限**：无法渲染UI，无法截图验证布局。
2. **CLI截图模式局限**：能截图但无法交互（点击按钮、推进流程）。
3. **需求**：既要渲染UI截图，又要驱动内部交互，还要外部脚本可控。

## Essence

通过文件通信桥接外部脚本与游戏内部：外部脚本写命令JSON到 `user://` 目录，游戏内 autoload 轮询读取并执行，结果写回JSON，外部脚本读取结果。

架构：
- **TestDriver autoload**：游戏启动时加载，每帧轮询 `user://test_cmd.json`，解析命令并执行（click、inspect、screenshot、click_and_capture等），结果写 `user://test_result.json`。
- **Python客户端**：写命令JSON，等待结果JSON，支持超时、重试、连续命令。
- **click_and_capture命令**：从游戏内部点击按钮并按帧间隔连续截图，消除外部通信延迟（0.3s/次），frame_interval=1时每帧0.017s，120帧覆盖2s动画。

关键点：
- autoload在所有场景都加载，是稳定的通信入口
- `user://` 目录（OS.get_user_dir()）游戏可读写，路径稳定
- process_mode 设置确保 autoload 在暂停时仍运行
- `_busy` 标志防止命令重入

## Approach

1. **创建TestDriver autoload**：
   - 在 `project.godot` 注册 autoload
   - `_process` 中轮询命令文件，`_busy` 标志防重入
   - 设置 `process_mode = PROCESS_MODE_MODE_ALWAYS` 确保暂停时仍运行
   - 命令分发：click → 查找节点并模拟点击；inspect → 遍历属性链返回值；screenshot → 截图保存；click_and_capture → 点击+连续截图
2. **Python客户端**：
   - `send_cmd(cmd)`：写JSON到命令文件，轮询结果文件，超时处理
   - 支持命令序列、重试、错误收集
3. **交互式CLI（game_cli.py）**：
   - 逐步发送单个命令到持续运行的游戏进程
   - AI实时决策每步操作，而非脚本一次跑完
   - PID文件管理避免误杀编辑器
4. **click_and_capture用于动画调试**：
   - frame_interval=1（每帧截图）捕捉单卡动画（1.25s需120帧）
   - 消除外部通信0.3s/次开销，时间分辨率达0.017s

## Faster Next Time

- **GUI测试用文件通信桥接**：headless不能截图、CLI不能交互时，autoload+文件通信是通用解。
- **autoload是稳定通信入口**：所有场景都加载，不受场景切换影响。
- **内部截图消除通信延迟**：动画调试用click_and_capture（游戏内部连续截图），而非外部逐次截图。
- **process_mode=ALWAYS**：确保测试驱动在游戏暂停时仍响应命令。

## Applicability Boundaries

- 适用：Godot/GUI应用交互测试、UI布局截图验证、动画逐帧调试、战斗流程自动化
- 不适用：纯逻辑单元测试（用GUT/pytest更轻量）、headless即可验证的场景、无文件系统访问的环境

## Evidence or Examples

- 项目文件：`scripts/test/test_driver.gd`（autoload）、`test_scene/game_cli.py`（Python客户端）
- 通信文件：`user://test_cmd.json`（命令）、`user://test_result.json`（结果）
- 命令示例：`{"cmd": "click", "path": "Button"}`、`{"cmd": "click_and_capture", "path": "EndTurn", "frames": 120, "frame_interval": 1}`
- 属性链遍历：`{"cmd": "inspect", "path": "GameManager", "props": "current_scene.name"}` 用于验证状态
- 与headless/CLI截图对比：headless不渲染、CLI截图不能交互，文件通信兼顾两者