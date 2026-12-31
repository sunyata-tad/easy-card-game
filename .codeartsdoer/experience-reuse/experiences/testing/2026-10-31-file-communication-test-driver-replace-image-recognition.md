---
id: 2026-10-31-file-communication-test-driver-replace-image-recognition
title: 文件通信测试驱动替代图像识别测试游戏
category: testing
nature: methodology
created_at: 2026-10-31T04:41:08
updated_at: 2026-10-31T04:58:58
tags: [godot, test-automation, file-communication, game-testing, python]
keywords: [TestDriver autoload, file communication, JSON command, poll execute, screenshot, analyzeImage, replace image recognition, human play speed, delay parameter, backend test]
problem_patterns: [image-recognition-low-efficiency, test-cannot-interact-game, human-speed-gameplay-automation]
source_sessions: [ses_e71841063ffehPqnn5MSw9WXEW]
project: card
severity: high
quality_score: 90
utility_score: 95
hit_count: 1
last_hit_at: 2026-11-02T20:06:03
low_quality_hit_count: 0
tier: S
related_experiences: [2026-10-31-godot-control-gui-input-signal-simulate-click, 2026-10-31-godot-inspect-property-chain-traversal, 2026-10-29-analyze-image-misses-small-ui-pixel-verify, 2026-10-30-godot-battle-resolve-flow-runtime-test, 2026-10-06-godot-scenetree-script-autonomous-screenshot-test]
---

# 文件通信测试驱动替代图像识别测试游戏

## Scenario

测试游戏 UI 时，图像识别（OCR + 对象检测）低效且不可靠：识别慢、误判多、无法精确获取节点属性。需要一种让 AI 像人类游玩一样运行游戏的测试方案，能点击按钮、选择骰子、出牌、截图，并以正常人类游玩速度全后台运行。

## Key Signals

1. **图像识别痛点**：analyzeImage 对小 UI 元素误判，无法获取节点内部状态（如手牌列表、敌人 HP、骰子装载状态）。
2. **需求**：AI 像游玩游戏一样运行，操作速度为正常人类游玩速度，可写接口但不可大改游戏逻辑。
3. **约束**：测试必须从主菜单开始，全后台运行，不能依赖人工观察。

## Essence

**方案**：文件通信测试驱动。Python 写 JSON 命令文件 → Godot 内 TestDriver autoload 轮询执行 → 写结果 JSON → Python 读取。用 `delay` 参数控制操作间隔，模拟人类游玩速度。

**为什么有效**：
1. **精确性**：直接调用游戏内方法/读取属性，不依赖图像识别，零误判。
2. **非侵入**：TestDriver 是 autoload，不修改游戏本身逻辑，只在测试时激活。
3. **可观测**：inspect 命令可读取任意节点属性链，get_state 命令返回结构化游戏状态。
4. **可验证**：screenshot + analyzeImage 组合用于视觉验证，inspect 用于数据验证，双重保障。

## Approach

1. **创建 TestDriver autoload**（GDScript）：
   - `_process(delta)` 轮询 `user://test_cmd.json`，读取命令，执行，写 `user://test_result.json`。
   - 设置 `process_mode = PROCESS_MODE_ALWAYS` 确保暂停时也能响应。
   - 支持命令：`ping`、`get_state`、`click`、`select_dice`、`play_card`、`end_turn`、`inspect`、`screenshot`、`list_buttons`、`press_key`、`get_viewport_info`。
2. **创建 Python 测试客户端**：
   - `send(action, args, delay)` 方法写命令、等待、读结果。
   - 封装高层方法：`click(text)`、`select_dice(index)`、`play_card(name)`、`wait_for_scene(name)`。
   - `delay` 参数控制操作间隔（1.0-3.0 秒模拟人类速度）。
3. **注册 autoload**：在 `project.godot` 的 `[autoload]` 段添加 `TestDriver="*res://scripts/test/test_driver.gd"`。
4. **写测试脚本**：从主菜单开始，按游戏流程点击/选骰子/出牌/截图，用 `get_state` 验证状态。
5. **验证修复**：截图 + analyzeImage 做视觉验证，inspect 做数据验证。

## Faster Next Time

- **模板**：TestDriver + Python 客户端可复用于任何 Godot 项目，只需适配 `get_state` 的属性映射。
- **关键命令**：`inspect(node_path, props)` 是调试利器，能读取任意节点属性链，替代多次截图猜测。
- **delay 设置**：页面切换 1.5-3.0s，按钮点击 0.3-1.0s，战斗结算 3.0-5.0s，模拟人类反应时间。
- **双重验证**：数据验证（inspect/get_state）+ 视觉验证（screenshot/analyzeImage），前者定位逻辑 bug，后者定位视觉 bug。
- **反模式**：不要用图像识别做游戏逻辑测试，它无法获取节点内部状态，且对小 UI 误判率高。

## Applicability Boundaries

- **适用**：Godot/Unity 等有脚本能力的游戏引擎，需要自动化测试游戏流程。
- **适用**：替代图像识别做精确的游戏状态验证和交互测试。
- **适用**：需要 AI 像人类一样游玩验证游戏可玩性的场景。
- **不适用**：纯视觉/UI 布局测试（仍需截图 + analyzeImage）。
- **不适用**：无脚本访问能力的闭源游戏。
- **前提**：游戏必须有可读的节点属性和可调用的方法（TestDriver 依赖反射式访问）。
- **互补方案**：`extends SceneTree` + `--script` 自主截图测试（见 related `2026-10-06-godot-scenetree-script-autonomous-screenshot-test`）适合单次截图验证/CI 流水线；文件通信测试驱动适合多步交互流程测试（点击→选骰子→出牌→截图→验证状态），两者互补，按测试复杂度选用。

## Evidence or Examples

- **项目实例**：`scripts/test/test_driver.gd`（TestDriver autoload）+ `test_scene/test_client.py`（Python 客户端）。
- **注册**：`project.godot:28` `TestDriver="*res://scripts/test/test_driver.gd"`。
- **通信文件**：`user://test_cmd.json`（命令）、`user://test_result.json`（结果）。
- **验证**：`test_play_game.py` 跑完 5 场战斗（含精英战 2 敌人），全程无崩溃，最终角色阵亡进入 GameOverScreen（正常游戏流程）。
- **对比**：图像识别测试无法获取手牌列表/敌人 HP/骰子状态，文件通信可精确获取并断言。