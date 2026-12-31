---
id: 2026-10-30-godot-add-child-busy-setting-up-call-deferred
title: Godot _ready 链路中 add_child 触发 "Parent node is busy setting up children"——用 call_deferred 延迟添加
category: debugging
nature: pitfall
created_at: 2026-10-30T14:03:47
updated_at: 2026-10-30T14:10:29
tags: [Godot, add_child, call_deferred, lifecycle, _ready, scene-tree]
keywords: [Godot 4, add_child, call_deferred, busy setting up children, _ready, _init, scene tree, Timer autostart, 节点忙, 子节点设置中, 延迟添加, 场景树时序, Parent node is busy]
problem_patterns: [_ready链路中add_child报busy错误, Timer未进入场景树导致start失败, 初始化阶段同步add_child被引擎拒绝]
source_sessions: [ses_e77eca833ffeWQQdL7UkbjPz5q]
project: card
severity: low
quality_score: 80
utility_score: 78
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-30-godot-onready-before-ready-pitfall
  - 2026-10-29-godot-layout-size-zero-call-deferred-read
---

# Godot _ready 链路中 add_child 触发 "Parent node is busy setting up children"——用 call_deferred 延迟添加

## Scenario

在节点 `_ready()` 或由 `_ready` 链路触发的同步初始化方法中，对父节点调用 `add_child()` 添加新子节点时，Godot 可能报错：

```
ERROR: Parent node is busy setting up children, `add_child()` failed. Consider using `add_child.call_deferred(child)` instead.
```

这发生在父节点正在处理其自身子节点设置阶段时，引擎拒绝在同帧内递归添加更多子节点。常见触发场景：在 `_init` / `_ready` / 由 `_ready` 间接触发的初始化方法（如 `setup_battle → _init → _setup_hand_scroll`）中对 `root_node` 执行 `add_child(timer)`。

## Key Signals

1. **错误信息**：`Parent node is busy setting up children, 'add_child()' failed. Consider using 'add_child.call_deferred(child)' instead.`
2. **紧随其后的关联错误**：`Unable to start the timer because it's not inside the scene tree. Either add it or set autostart to true.`——因 `add_child` 失败，Timer 未进入场景树，后续 `start()` 也失败。
3. **错误位置在 _ready / _init 链路**：GDScript backtrace 显示调用栈经过 `_ready` 或 `_init`。
4. **非致命但功能静默缺失**：后续逻辑可能继续运行（截图测试仍能跑），但被添加的节点（如 Timer）未进入场景树，其功能（定时回调）静默缺失，无异常抛出。

## Essence

Godot 在节点进入场景树时按序设置子节点。若在父节点 `_ready` 阶段（或由其触发的同步初始化）中对父节点 `add_child`，引擎检测到父节点仍在 "setting up children" 状态，拒绝递归添加以避免无限递归和状态不一致。

`call_deferred` 将 `add_child` 调度到下一帧执行，此时父节点已完成子节点设置，`add_child` 成功。

```
时序：
_ready() 触发 → 父节点进入 "setting up children" 状态
             → 同步调用 add_child(child) → 引擎拒绝（busy）
             ... 下一帧 ...
             → 父节点完成设置 → call_deferred("add_child", child) 执行 → 成功
```

## Approach

1. **识别错误**：运行时日志 grep `busy setting up children`，确认调用栈经过 `_ready` / `_init`。
2. **将 `add_child` 改为 `call_deferred`**：
   ```gdscript
   # ❌ 错误：_ready 链路中直接 add_child
   func _setup_hand_scroll() -> void:
       _hand_scroll_timer = Timer.new()
       _hand_scroll_timer.wait_time = 0.13
       _hand_scroll_timer.timeout.connect(_on_hand_scroll_tick)
       root_node.add_child(_hand_scroll_timer)  # busy 错误
       _hand_scroll_timer.start()               # add_child 失败 → start 也失败

   # ✅ 正确：call_deferred 延迟到下一帧
   func _setup_hand_scroll() -> void:
       _hand_scroll_timer = Timer.new()
       _hand_scroll_timer.wait_time = 0.13
       _hand_scroll_timer.timeout.connect(_on_hand_scroll_tick)
       root_node.add_child.call_deferred(_hand_scroll_timer)
       _hand_scroll_timer.start.call_deferred()  # start 也需延迟
   ```
3. **Timer 替代方案——用 `autostart`**：若 Timer 需在进入场景树后立即启动，设 `autostart = true`，Timer 进入场景树后自动启动，无需手动 `start()`，避免 `start` 时序问题：
   ```gdscript
   _hand_scroll_timer.autostart = true
   root_node.add_child.call_deferred(_hand_scroll_timer)
   ```
4. **若 add_child 后需立即操作子节点**（如设 `position` / 连信号）：该操作也需 `call_deferred`，或在子节点的 `_ready` 中执行（此时子节点已就绪）。
5. **验证**：运行后确认无 `busy setting up children` 错误，且 Timer 回调正常触发（日志出现定时器回调输出）。

## Faster Next Time

- **看到 `busy setting up children` 立即改 `call_deferred`**：`add_child.call_deferred(child)` 或 `call_deferred("add_child", child)`，这是错误信息直接提示的解法。
- **Timer 优先用 `autostart = true`**：避免 `add_child` 后手动 `start()` 的时序依赖，Timer 进入场景树自动启动。
- **检查 `add_child` 调用是否在 `_ready` / `_init` 链路**：GDScript backtrace 中出现 `_ready` / `_init` 即有此风险；在 `_process` / 信号回调（非 `_ready` 链路）中 `add_child` 不会触发 busy。
- **非致命错误也要修**：`busy` 错误不阻断执行，但被添加节点功能静默缺失——Timer 不回调、子节点不渲染，需运行时日志确认功能正常。

## Applicability Boundaries

- **适用**：Godot 4.x（3.x 同理），`_ready` / `_init` / 由其触发的同步初始化方法中的 `add_child`。
- **不适用**：在 `_process` / `_physics_process` / 信号回调（非 `_ready` 链路）中 `add_child`——此时父节点已完成设置，不会报 busy；父节点是刚 `new` 出来尚未进入场景树的纯对象——此时 `add_child` 会因 "parent not in tree" 报不同错误。
- **`call_deferred` 的代价**：`add_child` 推迟到下一帧，若逻辑依赖子节点**同帧**存在（如紧接着读取子节点 `size`），需改用 `await process_frame` 或调整时序。对 Timer 等无需同帧访问的节点，`call_deferred` 无额外成本。
- **Godot 版本**：Godot 4.x 稳定版本行为一致。

## Evidence or Examples

本项目（Godot 4.7.1 卡牌游戏 `card`）的 `_setup_hand_scroll` 踩中此陷阱：

**错误日志**：
```
ERROR: Parent node is busy setting up children, `add_child()` failed. Consider using `add_child.call_deferred(child)` instead.
ERROR: Unable to start the timer because it's not inside the scene tree. Either add it or set autostart to true.
```

**调用栈**（GDScript backtrace）：
```
[0] _setup_hand_scroll (res://scripts/battle/ui_controller.gd:218)
[1] _init (res://scripts/battle/ui_controller.gd:108)
[2] setup_battle (res://scripts/battle/battle_controller.gd:66)
[3] _initialize_battle (res://scripts/battle.gd:101)
[4] receive_data (res://scripts/battle.gd:81)
[5] _ready (res://test_scene/test_actor_slot_ui.gd:27)
```

**问题代码**（`scripts/battle/ui_controller.gd:217-218`）：
```gdscript
root_node.add_child(_hand_scroll_timer)  # root_node 正在 setting up children
_hand_scroll_timer.start()               # Timer 未入树 → start 失败
```

**影响**：非致命，截图测试仍能运行并生成截图，但手牌边缘滚动 Timer 功能可能缺失。此错误在本次会话中未修复（优先级低，非阻断），但已定位根因和解法。