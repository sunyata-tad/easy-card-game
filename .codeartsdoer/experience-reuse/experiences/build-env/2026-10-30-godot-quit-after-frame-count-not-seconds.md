---
id: 2026-10-30-godot-quit-after-frame-count-not-seconds
title: Godot CLI `--quit-after N` 的 N 是帧数而非秒数——需按帧率换算等待时长
category: build-env
nature: pitfall
created_at: 2026-10-30T14:03:47
updated_at: 2026-10-30T14:10:29
tags: [Godot, CLI, quit-after, frame-count, testing, screenshot]
keywords: [Godot 4, --quit-after, quit after, frame count, frames, seconds, fps, CLI参数, 帧数, 秒数, 自动退出, 截图测试, 测试脚本挂起, 帧率换算]
problem_patterns: [--quit-after误用秒数导致测试提前退出, 截图未生成因quit-after帧数不足, 测试逻辑未执行完被引擎终止]
source_sessions: [ses_e77eca833ffeWQQdL7UkbjPz5q]
project: card
severity: low
quality_score: 82
utility_score: 78
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-28-godot-scenetree-screenshot-correct-pattern
---

# Godot CLI `--quit-after N` 的 N 是帧数而非秒数——需按帧率换算等待时长

## Scenario

用 Godot CLI 运行测试脚本时，常用 `--quit-after N` 防止脚本异常挂起。参数名暗示 "N 秒后退出"，但实际 **N 是帧数**。在 60fps 下 `--quit-after 60` 仅约 1 秒就退出，不足以完成场景初始化 + 渲染 + 截图，导致测试未执行完就被终止，截图未生成，日志截断在初始化阶段。

## Key Signals

1. **`--quit-after 60` 运行后几乎立即退出**：测试逻辑未执行完，日志只打印到初始化阶段。
2. **截图未生成**：`_process` 帧计数未达到截图阈值（如第 30 帧）就被 `quit`，或 `await` 计时器未到期。
3. **日志截断**：无 `SCREENSHOT_SAVED` / `Test complete` 等后续输出，但无错误——是正常退出而非崩溃。
4. **误以为是秒数**：加大到 "60 秒" 等待很久但实际只等了 1 秒（60 帧 / 60fps）。

## Essence

Godot 的 `--quit-after <frames>` 参数指定**帧数**，引擎在主循环运行指定帧数后自动退出。换算关系：

```
实际等待秒数 = frames / fps
```

默认 60fps 下：
- `--quit-after 60` → 1 秒
- `--quit-after 300` → 5 秒
- `--quit-after 400` → 6.7 秒
- `--quit-after 600` → 10 秒

测试通常需要：场景初始化（2-3 秒）+ 渲染稳定（1-2 帧）+ 截图逻辑执行，因此 `--quit-after 60`（1 秒）远远不够，需 300-600 帧。

## Approach

1. **按所需等待时长 × 帧率计算帧数**：
   ```bash
   # 需 6 秒（60fps）→ 400 帧
   godot --path <project> -s test.gd --quit-after 400

   # 需 10 秒 → 600 帧
   godot --path <project> -s test.gd --quit-after 600
   ```
2. **估算公式**：`frames ≈ 所需秒数 × 60`（默认帧率）。
3. **脚本内用 print 标记各阶段**，确认执行流到达截图步骤后再 `quit`：
   ```gdscript
   print("TEST: _wait_and_shoot start")
   await get_tree().create_timer(3.0).timeout
   print("TEST: timer done, taking screenshot")
   _take_screenshot()
   print("SCREENSHOT_SAVED")
   ```
4. **更精确的替代方案**：脚本内用 `get_tree().quit()` 自主退出，`--quit-after` 仅作兜底防挂起（设一个远大于正常耗时的帧数，如 1800 = 30 秒）。

## Faster Next Time

- **`--quit-after N`：N 是帧数不是秒数！** 按 `N ≈ 秒数 × 60` 估算。
- **测试截图至少 `--quit-after 300`（5 秒）起**，复杂场景初始化用 400-600。
- **脚本内加 print 标记阶段**：确认流程完整到达截图步骤，而非被 `quit-after` 提前终止。
- **优先用脚本内 `get_tree().quit()` 自主退出**：`--quit-after` 仅兜底，设远大于正常耗时（如 1800 帧 = 30 秒）。
- **看到日志截断 + 无错误 + 无截图**：第一反应检查 `--quit-after` 是否太小（误用秒数）。

## Applicability Boundaries

- **适用**：Godot 4.x CLI `--quit-after` 参数（`godot --quit-after N`）。
- **帧率**：默认 60fps；若项目 `project.godot` 设了 `physics/common/physics_ticks_per_second` 或 `application/run/max_fps` 不同值，需相应调整换算。
- **不适用**：编辑器内运行（无 `--quit-after` 参数）；脚本内 `get_tree().quit()` 自主退出（不受 `--quit-after` 限制，先于帧数到达时退出）。
- **Godot 版本**：Godot 4.x 稳定版本 `--quit-after` 语义均为帧数。

## Evidence or Examples

本项目（Godot 4.7.1 卡牌游戏 `card`）的截图测试踩中此陷阱：

**错误用法**：
```bash
godot --path . -s test_scene/test_actor_slot_ui.gd --quit-after 60
```
日志输出：
```
TEST: _ready start
TEST: _setup_battle
TEST: _init_battle
TEST: _wait_and_shoot start
# ← 到此退出，60 帧 ≈ 1 秒，计时器未到期
# 无 "timer done, taking screenshot"
# 无 SCREENSHOT_SAVED
```

**正确用法**：
```bash
godot --path . -s test_scene/test_actor_slot_ui.gd --quit-after 400
```
日志输出：
```
TEST: _ready start
TEST: _setup_battle
TEST: _init_battle
TEST: _wait_and_shoot start
玩家回合
TEST: timer done, taking screenshot
SCREENSHOT_SAVED: user://actor_slot_ui_test.png
```

400 帧 ≈ 6.7 秒，足够完成场景初始化（含战斗 setup）+ 3 秒计时器等待 + 截图保存。

**注**：`2026-10-28-godot-scenetree-screenshot-correct-pattern` 提到 `--quit-after 60` 但说的是"防止脚本异常时挂起"，未明确说明 60 是帧数及换算关系——本经验补充此反直觉语义。