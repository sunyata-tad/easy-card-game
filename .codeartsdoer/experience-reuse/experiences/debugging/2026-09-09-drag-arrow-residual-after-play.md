---
id: 2026-09-09-drag-arrow-residual-after-play
title: 拖拽辅助元素在动作完成后残留显示的根因排查
category: debugging
nature: pitfall
created_at: 2026-09-09T14:47:03
updated_at: 2026-10-23T01:34:17
tags: [Godot, 拖拽箭头, 可见性管理, 状态残留, Bug修复]
keywords: [Godot, DragArrow, set_points, is_visible, visible flag, arrow residual, drag visual cleanup, force visible, state leak, draw after action]
problem_patterns: [辅助元素可见性状态泄漏, 强制设可见覆盖外部隐藏意图]
source_sessions: [ses_f9828b599ffehqTpG3dV8NTMlb]
project: card
severity: high
quality_score: 85
hit_count: 1
last_hit_at: 2026-10-23T01:18:02
low_quality_hit_count: 0
tier: S
related_experiences: [2026-09-09-card-drag-interaction-state-tracking, 2026-09-09-signal-never-emitted-due-to-missing-flag-set, 2026-10-23-godot-container-rebuild-free-vs-queue-free]
---

# 拖拽辅助元素在动作完成后残留显示的根因排查

## Scenario

卡牌拖拽到目标位置打出后，指向目标的箭头（DragArrow）应消失。实际现象：打出卡牌后箭头仍然残留在屏幕上。外部已调用 `hide()` 或 `visible = false`，但箭头依然可见。

## Key Signals

- 症状：打出卡牌后箭头残留屏幕，不消失
- 误导线索：最初怀疑是打出逻辑未调用 hide()，但检查发现 hide() 已被调用
- 关键信号：`set_points()` 方法内部有 `is_visible = true` 的强制赋值，覆盖了外部的 hide() 调用
- 调用顺序：外部先 hide() → 某处后续仍调用 set_points() → set_points() 内部强制 is_visible = true → 箭箭头再次显示

## Essence

**根因链**：`set_points()` 方法在更新箭头端点时无条件设置 `is_visible = true`，这是一个"确保更新时可见"的防御性设计，但与外部生命周期管理冲突。当打出流程中先 hide() 后仍有代码路径调用 set_points() 时，强制可见覆盖了隐藏意图。

**通用模式**：辅助视觉元素的方法不应无条件修改自身可见性。可见性是生命周期状态，应由拥有者（调用方）管理，而非被绘制方法副作用修改。

## Approach

1. 定位残留元素的更新方法，检查是否在方法内部无条件设置 `visible = true` 或 `show()`
2. 确认调用顺序：外部 hide() 是否被后续的更新调用"复活"
3. 修复策略（优先级排序）：
   - **首选**：移除方法内部的 `is_visible = true`，让可见性完全由调用方控制
   - **次选**：改为条件设置——只在已经可见时才更新：`if is_visible: set_points(...)`
   - **兜底**：确保调用方在 hide() 后不再调用更新方法
4. 验证：打出卡牌后确认箭头 `is_visible == false` 且不再被任何代码路径设为 true

## Faster Next Time

- 辅助视觉元素（箭头、高亮、提示框等）残留显示时，第一步检查其更新方法是否无条件强制可见
- 设计辅助元素的更新方法时，**不要在方法内部修改可见性**，可见性归调用方管理
- 如果必须防御性设可见，用条件而非无条件：`if not is_visible: return`（不可见时跳过更新）

## Applicability Boundaries

- 适用于 Godot Node2D/Control 的辅助视觉元素（箭头、高亮、选中框、提示等）
- 适用于"外部管理生命周期 + 内部方法更新内容"的设计模式
- 不适用于元素自身完全管理可见性的自包含组件
- **与"节点生命周期残留"区分**：若残留伴随着元素数量异常（新旧节点并存、容器 `get_child_count()` 偏大），则根因是 `queue_free()` 同帧延迟释放，而非本条可见性泄漏，见 `2026-10-23-godot-container-rebuild-free-vs-queue-free`。

## Evidence or Examples

- 项目 `card` 中 `DragArrow.set_points()` 原代码：
  ```gdscript
  func set_points(from: Vector2, to: Vector2):
      is_visible = true  # ← 问题：无条件强制可见
      _from = from
      _to = to
      queue_redraw()
  ```
- 修复为：
  ```gdscript
  func set_points(from: Vector2, to: Vector2):
      if not is_visible:
          return  # 不可见时跳过更新，避免"复活"
      _from = from
      _to = to
      queue_redraw()
  ```
- 调用链：打出卡牌 → `drag_arrow.hide()` → 某处仍调用 `drag_arrow.set_points()` → 原 `is_visible = true` 使箭头复活