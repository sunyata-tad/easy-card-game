---
id: 2026-09-09-signal-never-emitted-due-to-missing-flag-set
title: 信号永不发射：分支逻辑中缺少状态标记赋值导致的静默失败
category: debugging
nature: pitfall
created_at: 2026-09-09T14:47:03
updated_at: 2026-09-09T14:52:39
tags: [Godot, 信号, 静默失败, 分支逻辑, 状态标记]
keywords: [Godot, signal not emitted, is_pressed flag, is_select_mode, _gui_input, card_clicked, silent failure, branch missing assignment, state flag, event handling]
problem_patterns: [分支只 pass 未设标记, 信号发射依赖前置标记但标记从未被设]
source_sessions: [ses_f9828b599ffehqTpG3dV8NTMlb]
project: card
severity: high
quality_score: 83
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: [2026-09-09-card-drag-interaction-state-tracking, 2026-09-09-drag-arrow-residual-after-play]
---

# 信号永不发射：分支逻辑中缺少状态标记赋值导致的静默失败

## Scenario

卡牌弃牌功能中，点击卡牌应触发 `card_clicked` 信号。在"选择模式"（`is_select_mode = true`）下点击卡牌无任何反应，信号未被发射。无报错、无异常，纯静默失败。

## Key Signals

- 症状：选择模式下点击卡牌无反应，`card_clicked` 信号未发射
- 无错误日志、无运行时异常——典型的静默失败
- 误导线索：最初怀疑信号连接断开，但检查 `connect()` 正常
- 关键信号：`_gui_input` 中 `is_select_mode` 分支只有 `pass`，未设置 `is_pressed = true`
- `card_clicked` 的发射条件依赖 `is_pressed == true`，但该标记在选择模式分支中从未被赋值

## Essence

**根因链**：`_gui_input` 处理鼠标按下时有多个分支（普通模式、选择模式等）。普通模式分支设置了 `is_pressed = true`，但选择模式分支只有 `pass`。后续 `MOUSE_BUTTON_UP` 处理中，`card_clicked` 的发射以 `is_pressed == true` 为前提。选择模式下 `is_pressed` 始终为 false，信号永不发射。

**通用模式**：当信号发射依赖一个状态标记，而该标记只在部分分支中被设置时，遗漏任一分支的标记赋值会导致该分支路径上的信号静默失败。`pass` 是最危险的——它不报错，只是什么都不做。

## Approach

1. 信号未发射且无报错时，首先检查信号发射的前置条件（if 守卫）依赖哪些状态标记
2. 逆向追踪每个标记的所有赋值点，确认是否覆盖了所有代码路径分支
3. 特别检查每个分支是否为 `pass`——`pass` 意味着"什么都不做"，包括不设置必要的标记
4. 修复：在遗漏的分支中补充标记赋值
   ```gdscript
   if is_select_mode:
       is_pressed = true  # ← 原来只有 pass，缺少这行
   ```
5. 验证：在选择模式下点击卡牌，确认 `card_clicked` 信号正常发射

## Faster Next Time

- 信号静默失败（无报错但不触发）时，第一步：检查信号发射的 if 守卫依赖哪些标记，然后追踪每个标记在所有分支中的赋值情况
- 代码审查时，任何 `pass` 分支都要问：这个分支是否需要设置状态标记？如果其他分支设置了，这个分支大概率也需要
- 信号发射前置条件应尽量简单（直接发射而非依赖标记），或在 `_gui_input` 入口统一设置标记，分支只负责差异化逻辑

## Applicability Boundaries

- 适用于 GDScript 信号发射依赖状态标记的场景
- 适用于多分支事件处理中部分分支遗漏赋值的一般情况
- 不适用于信号连接本身断开的场景（那是 connect/disconnect 问题）
- 不适用于信号发射条件故意为 false 的设计（那是逻辑错误而非遗漏）

## Evidence or Examples

- 项目 `card` 中 `Card._gui_input()` 原代码：
  ```gdscript
  func _gui_input(event):
      if event is InputEventMouseButton and event.pressed:
          if is_select_mode:
              pass  # ← 问题：未设 is_pressed
          else:
              is_pressed = true
      elif event is InputEventMouseButton and not event.pressed:
          if is_pressed:
              card_clicked.emit(self)  # ← 选择模式下永不触发
  ```
- 修复：在 `is_select_mode` 分支中添加 `is_pressed = true`
- 根因：`pass` 是静默失败的高危源——不报错但也不做任何事