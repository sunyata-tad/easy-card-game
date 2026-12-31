---
id: 2026-10-16-stale-press-flag-reenters-interaction-mode
title: 陈旧按压状态标记导致交互模式重入：分支退出时须清除 press flag
category: debugging
nature: pitfall
created_at: 2026-10-16T17:08:51
updated_at: 2026-10-16T19:38:11
tags: [Godot, 状态标记, 陈旧状态, 交互重入, 事件处理]
keywords: [Godot, is_pressed stale, is_awaiting_target, _input re-trigger, interaction mode reentry, state flag cleanup, branch exit, mouse release, aim mode, false positive]
problem_patterns: [分支退出未清除状态标记导致全局输入处理器看到陈旧状态, press flag 未 reset 导致交互模式非预期重入]
source_sessions: [ses_ec4e81a30ffenQ1NDikSCTSkxn]
project: card
severity: high
quality_score: 85
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences: [2026-09-09-signal-never-emitted-due-to-missing-flag-set, 2026-09-09-drag-arrow-residual-after-play, 2026-09-09-card-drag-interaction-state-tracking]
---

# 陈旧按压状态标记导致交互模式重入：分支退出时须清除 press flag

## Scenario

卡牌交互中，某些卡牌打出后需要选择目标（`is_awaiting_target = true`）。鼠标释放时，`_handle_mouse_release` 根据是否等待目标分两个分支：普通分支直接打出并清除 `is_pressed`；等待目标分支进入瞄准模式但**未清除 `is_pressed`**。释放后，全局 `_input` 方法仍看到 `is_pressed == true`，继续为该卡牌处理鼠标事件，导致瞄准模式被非预期地重新触发——用户释放鼠标后箭头不消失，交互无法正常退出。

## Key Signals

- 症状：鼠标释放后箭头不消失，瞄准模式似乎"卡住"或被重新触发
- 误导线索：最初怀疑是箭头可见性问题（类似 `2026-09-09-drag-arrow-residual-after-play`），但 `hide()` 已被调用
- 第二误导：怀疑信号清理遗漏（类似 `2026-10-10-signal-chain-temporary-ui-multi-guard-cleanup`），但多重清理保险已到位
- 关键信号：在 `_input` 中加日志发现释放后 `is_pressed` 仍为 `true`，`_input` 继续进入卡牌事件处理逻辑
- 根因定位：`_handle_mouse_release` 的 `is_awaiting_target` 分支处理了目标选择流程，但遗漏了 `is_pressed = false` 赋值

## Essence

**根因链**：`_handle_mouse_release` 有两个分支——普通打出分支和等待目标分支。普通分支清除了 `is_pressed = false`，但等待目标分支只设置了 `is_awaiting_target` 相关状态，未清除 `is_pressed`。全局 `_input` 方法以 `is_pressed == true` 作为"该卡牌正在被交互"的判据，因此释放后 `_input` 仍认为卡牌处于按压状态，继续处理鼠标移动事件，重新触发瞄准模式。

**通用模式**：当一个交互处理函数有多个分支（立即执行 / 延迟执行 / 等待目标 / 取消），**每个分支都必须清除所有表示"交互进行中"的状态标记**。遗漏清除任一分支的标记，会导致全局输入处理器看到陈旧状态，产生非预期的交互重入（false positive）。这与 `2026-09-09-signal-never-emitted-due-to-missing-flag-set` 互为对偶：那里是分支未 **SET** 标记导致信号不发射（false negative），这里是分支未 **CLEAR** 标记导致交互重入（false positive）。

## Approach

1. **确认症状类型**：交互释放后"卡住"或"重触发"，而非"无反应"——这是陈旧状态（false positive）的特征，与信号不发射（false negative）方向相反
2. **在全局 `_input` 入口加日志**：打印 `is_pressed` 和相关交互标记的值，确认释放后哪些标记仍为 `true`
3. **逆向追踪未清除的标记**：找到释放处理函数（如 `_handle_mouse_release`），检查其所有分支是否都清除了该标记
4. **修复**：在遗漏清除的分支中补充 `is_pressed = false`
5. **验证**：释放鼠标后确认 `_input` 不再处理该卡牌的事件，瞄准模式正常退出，箭头消失

## Faster Next Time

- 交互释放后"卡住"或"重触发"（而非"无反应"）时，第一步在 `_input` 入口打印 `is_pressed`——若释放后仍为 `true`，立即定位到释放处理函数的分支遗漏清除
- 区分两种方向：**"无反应"→ 检查分支是否遗漏 SET（false negative）**；**"卡住/重触发"→ 检查分支是否遗漏 CLEAR（false positive）**
- 代码审查时，对交互处理函数的每个分支，检查两件事：① 该分支是否设置了所有需要的标记（防 false negative）；② 该分支是否清除了所有"交互进行中"标记（防 false positive）
- 设计建议：在 `_handle_mouse_release` 函数入口统一清除 `is_pressed = false`，各分支只负责差异化逻辑——避免每个分支各自管理清除

## Applicability Boundaries

- **适用**：全局 `_input` / `_gui_input` 依赖状态标记判断交互进行中的场景；交互处理函数有多个分支（立即执行 / 延迟 / 等待目标 / 取消）的场景；释放后交互"卡住"或"重触发"的症状
- **不适用**：交互处理函数只有单分支（无遗漏风险）；状态标记由信号链自动管理而非手动设置的场景；箭头残留因 `set_points()` 强制可见导致的场景（参见 `2026-09-09-drag-arrow-residual-after-play`）
- **与对偶经验的关系**：本经验是 false positive 方向（未 CLEAR → 重入），`2026-09-09-signal-never-emitted-due-to-missing-flag-set` 是 false negative 方向（未 SET → 不触发）。两者根因模式相同（分支遗漏标记赋值），但症状方向相反，检测和修复策略也不同

## Evidence or Examples

- 项目 `card` 中 `Card._handle_mouse_release()` 原代码结构：
  ```gdscript
  func _handle_mouse_release():
      if is_awaiting_target:
          # 进入瞄准模式，等待目标选择
          # ← 遗漏：未清除 is_pressed = false
          pass
      else:
          # 普通打出
          is_pressed = false
          card_clicked.emit(self)
  ```
- 全局 `_input` 依赖 `is_pressed` 判断是否处理该卡牌事件：
  ```gdscript
  func _input(event):
      if is_pressed and event is InputEventMouseMotion:
          # 释放后 is_pressed 仍为 true → 继续处理 → 重新触发瞄准
          _update_aim(event.global_position)
  ```
- 修复：在 `is_awaiting_target` 分支中添加 `is_pressed = false`
- 更优设计：在函数入口统一清除，分支只做差异化逻辑：
  ```gdscript
  func _handle_mouse_release():
      is_pressed = false  # 统一清除，避免分支遗漏
      if is_awaiting_target:
          # 瞄准模式逻辑
      else:
          card_clicked.emit(self)
  ```