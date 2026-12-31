---
id: 2026-11-02-godot-scenetree-script-await-process-frame-not-trigger
title: extends SceneTree 脚本用 --script 运行时 await process_frame 不触发，需改 extends Control + .tscn
category: testing
nature: pitfall
created_at: 2026-11-02T22:15:18
updated_at: 2026-11-02T22:22:02
tags: [godot, gdscript, scenetree, await, process-frame, test-script, timeout]
keywords: [extends SceneTree, --script, await process_frame, get_tree().process_frame, timeout, hang, extends Control, tscn, test scene]
problem_patterns: [test-script-await-hang, scenetree-process-frame-not-pumping]
source_sessions: [ses_e63d9057cffefeVlw7B3mi3s5Y]
project: card-godot
severity: high
quality_score: 88
utility_score: 100
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences: [2026-10-07-gdscript-async-function-await-required, 2026-10-28-godot-scenetree-screenshot-correct-pattern, 2026-10-30-godot-headless-regression-test-timeout]
---

# extends SceneTree 脚本用 --script 运行时 await process_frame 不触发

## Scenario

在 Godot 4 中写一次性测试/截图脚本，希望渲染若干帧后截图再自动退出。常见写法是 `extends SceneTree` 的 `.gd` 脚本，通过 `godot --path . -s res://test.gd`（`--script`）运行，在 `_ready` 里 `await get_tree().process_frame` 等帧。

## Key Signals

- 命令行启动后**无任何输出**，进程不退出。
- bash 工具报 `terminated command after exceeding timeout 45000 ms` / `60000 ms`。
- 没有报错、没有截图生成、没有 print 输出——脚本像"卡在 await 上"。
- 改成同步代码（不 await）能正常跑完，一旦加 `await get_tree().process_frame` 就挂住。

## Essence

`extends SceneTree` 的脚本以 `--script` 模式运行时，**主循环不会以同样方式 pump 帧事件**，`await get_tree().process_frame` 的恢复条件不满足，协程永远挂起，进程表现为静默超时。这不是脚本语法错误，而是该运行模式下事件循环语义与正常场景树运行不同。

正确做法：把测试入口改成 `extends Control` 的 `.tscn` 场景，用 `godot --path . res://test.tscn` 运行。场景作为根节点正常进入主循环，`await get_tree().process_frame` 按预期每帧恢复，截图/退出都能执行。

## Approach

1. 将测试脚本从 `extends SceneTree` 改为 `extends Control`（或 `extends Node`）。
2. 新建一个最小 `.tscn`，根节点挂该脚本：
   ```
   [gd_scene load_steps=2 format=3]
   [ext_resource type="Script" path="res://test.gd" id="1"]
   [node name="root" type="Control"]
   offset_right = 1152.0
   offset_bottom = 648.0
   script = ExtResource("1")
   ```
3. 运行：`godot --path . res://test.tscn`（不要用 `-s` / `--script`）。
4. 在 `_ready` 里 `await get_tree().process_frame` 等帧、截图、`get_tree().quit()`。
5. 若脚本需要构造子节点，在 `_ready` 里 `add_child(...)` 即可，场景树会正常驱动它们。

## Faster Next Time

- 写 Godot 一次性测试/截图脚本时，**默认用 `extends Control` + `.tscn`**，不要用 `extends SceneTree` + `--script`。
- 超时且无输出 + 脚本含 `await get_tree().process_frame` + 用 `-s` 启动 → 立即怀疑本坑，改 `.tscn` 运行，不要继续在脚本逻辑里找 bug。
- bash 超时后记得检查是否有残留 godot 进程（按 PID 杀，不要通配符杀编辑器）。

## Applicability Boundaries

- 适用于：Godot 4 一次性测试/截图/几何验证脚本，需要等帧或 await 异步。
- 不适用于：纯同步、不 await 的脚本（`--script` 能跑完）；headless `--quit-after N` 模式（由引擎主动退出，不依赖 await 恢复）。
- 已确认 Godot 4.7.1 mono 版本表现如此；其他版本未验证但行为一致风险高。

## Evidence or Examples

- 卡住写法：`extends SceneTree` + `func _ready(): await process_frame; ...` + `godot -s res://test.gd` → 超时 45s/60s 无输出。
- 改写后：`extends Control` + `test.tscn` + `godot res://test.tscn` → 正常输出"几何检查...截图已保存"并退出。
- 项目本地文件：`test_scene/test_clash_real.gd`（extends Control）+ `test_scene/test_clash_real.tscn`。