---
id: 2026-10-31-multi-path-signal-handler-mode-flag-early-return
title: 多交互路径复用同一信号，handler 的 mode flag 守卫使非主路径早退丢弃事件
category: debugging
nature: pitfall
created_at: 2026-10-31T05:22:25
updated_at: 2026-10-31T05:22:25
tags: [signal-reuse, mode-flag, early-return, interaction-path, handler-guard, silent-drop]
keywords: [signal reuse, mode flag, early return, handler guard, is_dragging, drag_ended, drag_started, card_played, interaction path, aim mode, select mode, silent drop, 多交互路径, 信号复用, handler 早退, 攻击卡被吞]
problem_patterns: [同一信号多路径 emit 但 handler 用单一 mode flag 守卫, 非主路径未设 mode flag 导致 handler 早退, 信号已发射但事件被丢弃]
source_sessions: [ses_e71ea79d0ffeteWFHgSPmM37Us]
project: card-godot
severity: high
quality_score: 86
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-31-godot-card-play-new-flow-dice-load-silent-loss
  - 2026-10-31-loop-early-exit-skip-resource-recycle
  - 2026-09-09-signal-never-emitted-due-to-missing-flag-set
  - 2026-10-07-card-drag-two-phase-aim-ux-anti-pattern
---

# 多交互路径复用同一信号，handler 的 mode flag 守卫使非主路径早退丢弃事件

## Scenario

UI 交互中，同一信号被多种交互路径 emit，但信号 handler 开头用一个 mode flag（如 `is_dragging`）做早退守卫。主路径会设置该 flag，非主路径不会——非主路径 emit 的信号到达 handler 后，第一行 `if not mode_flag: return` 直接返回，事件被静默丢弃。对象停留在中间状态（如瞄准位置），既不完成操作也不回退。

该模式常见于：卡牌/棋子游戏的"拖拽打出"与"选中→瞄准→释放"并存的双交互路径、编辑器的"拖拽放置"与"点击选择→确认放置"双路径、列表的"拖拽排序"与"键盘选中→移动"双路径。只要同一信号被复用且 handler 用单一 flag 守卫，非主路径就会触发此 bug。

## Key Signals

- **差异化症状（最强信号）**：只有特定类型的对象受影响。如"只有攻击卡被吞，防御卡正常"——差异直接指向两类对象的交互路径不同（攻击卡需目标走瞄准路径，防御卡无需目标走直接路径）。
- 信号已 emit（可在 emit 处加 print 确认），但 handler 内的后续逻辑未执行（在 handler 入口加 print 不触发或触发后立即 return）。
- 对象停在交互中间态（如瞄准位置、悬浮位置），既未完成操作也未回退到初始状态——"飞到不知道什么地方去了"。
- 数据层测试通过但 UI 层仍有问题——分层验证时数据层守恒，说明数据回收逻辑正确，问题在 UI 事件未到达数据层。
- 无报错、无异常——`return` 是静默的，不像抛异常那样可观测。

## Essence

核心问题：**handler 假设信号只来自主路径，用主路径的 mode flag 做前置守卫。但信号被复用，非主路径也会 emit 该信号，且非主路径不设置该 flag。handler 的 `if not mode_flag: return` 把非主路径的事件当作"无效状态"丢弃。**

```
主路径:   drag_started → is_dragging=true → ... → drag_ended.emit()
                                                          ↓
非主路径: select → aim → release → drag_ended.emit()      ↓
                                  (is_dragging 仍为 false) ↓
                          handler: if not is_dragging: return  ← 早退，事件丢弃
```

**与"信号永不发射"的区别**：`2026-09-09-signal-never-emitted-due-to-missing-flag-set` 是信号**本身未 emit**（发射条件依赖的标记未设置）。本经验是信号**已 emit 但 handler 早退丢弃**——发射端正常，接收端守卫过严。两者症状相似（都是静默无反应），但根因在链路的不同端。

## Approach

**排查决策树**：

1. **确认信号是否 emit**：在 emit 处加 `print("emit drag_ended")`。若打印触发但 handler 逻辑未执行，问题在 handler 早退。
2. **确认 handler 是否早退**：在 handler 入口加 `print("handler entered, is_dragging=%s" % is_dragging)`。若 `is_dragging=false` 且随后 return，即定位到 mode flag 守卫问题。
3. **追踪 mode flag 的所有赋值点**：grep `is_dragging = true`。若只有 `drag_started` handler 设置它，而当前路径未触发 `drag_started`，则该路径必然 `is_dragging=false`。
4. **确认信号被哪些路径 emit**：grep `drag_ended.emit`。若多于一个 emit 点，确认每个 emit 点对应的交互路径是否都设置了 mode flag。

**修复模式（payload 检查提到 mode flag 检查之前）**：

```gdscript
# 错误：mode flag 守卫在 payload 检查之前，非主路径被早退
func _on_drag_ended(card, end_pos):
    if not is_dragging:          # 非主路径在此 return，不检查 target
        return
    var target = get_target_at(end_pos)
    if target:
        drop.emit(card, target)
    # ...

# 正确：payload 检查提到 mode flag 之前，无论哪条路径都先处理 payload
func _on_drag_ended(card, end_pos):
    var target = get_target_at(end_pos)
    if target:                   # 有目标 → 无论是否拖拽都处理
        drop.emit(card, target)
        clear_drag_state()
        return
    if not is_dragging:          # 无目标且非拖拽 → 恢复位置
        reset_position()
        clear_drag_state()
        return
    # 无目标但正在拖拽 → 拖拽释放逻辑
    # ...
```

关键点：**把"是否有有效 payload"（target）的检查放在"是否处于某模式"（is_dragging）的检查之前**。payload 存在时无论哪条路径都应处理；payload 不存在时才用 mode flag 区分回退行为。

## Faster Next Time

- **差异化线索是第一信号**：用户报告"只有 X 类型异常"时，立即对比 X 与正常类型的交互路径差异——差异点即是 bug 根因。不要在两类对象共用的数据层上浪费时间。
- **分层验证隔离法**：数据层测试通过但问题仍存在 → 问题在事件未到达数据层（UI 事件被丢弃），而非数据层逻辑错误。用"在数据层入口加 print"确认事件是否到达。
- **静态检查清单**：
  1. grep 信号的所有 `.emit` 点，若多于一个，确认 handler 是否对所有 emit 路径都有效。
  2. handler 开头若有 `if not some_flag: return`，grep `some_flag = true` 的所有赋值点，确认每个 emit 路径都会设置该 flag。
  3. 若存在不设置 flag 的 emit 路径，该路径的信号必然被 handler 早退丢弃。
- **emit 端 vs handler 端调试**：信号静默无反应时，先在 emit 处加 print 确认"发射了"，再在 handler 入口加 print 确认"接收了"——两端都 print 可区分"未发射"与"接收后早退"。

## Applicability Boundaries

- **适用**：同一信号被多种交互路径 emit；handler 用单一 mode flag 做前置早退守卫；非主路径不设置该 flag。常见于"拖拽"与"选中→瞄准→释放"并存的双路径交互。
- **不适用**：信号只有一个 emit 点（无复用，handler 守卫安全）；非主路径也设置了 mode flag（守卫不会早退）；handler 不做 mode flag 守卫而是直接处理 payload（无早退风险）。
- **与 `2026-09-09-signal-never-emitted-due-to-missing-flag-set` 的区分**：本经验是"信号已 emit 但 handler 早退"（接收端问题）；该经验是"信号未 emit"（发射端问题）。排查时先在 emit 处加 print 区分两者。
- **语言无关**：该模式与具体语言无关，GDScript 信号 / C# event / JS addEventListener / Qt signal-slot 等均适用。

## Evidence or Examples

项目本地证据（card-godot，2026-10-31 探索）：

- **症状**：用户报告"只有攻击卡被吞"+"飞到不知道什么地方去了"。防御卡正常装载到骰子。
- **根因**：攻击卡（需目标）走"选中→瞄准→释放"路径，emit `drag_ended`；防御卡（无需目标）走"选中→再次点击"路径，emit `card_play_requested`。两条路径信号不同，但攻击卡的 `drag_ended` handler 有 `is_dragging` 守卫。
- **关键代码** `scripts/battle/ui_controller.gd` `_on_card_drag_ended` 原实现：
  ```gdscript
  func _on_card_drag_ended(card, end_pos):
      if not is_dragging:        # 选中→瞄准→释放路径未触发 drag_started，is_dragging=false
          return                 # 早退，不检查 target，不装载到骰子
      var target = _get_target_at_position(end_pos)
      if target:
          card_dropped.emit(card, target)
      # ...
  ```
- **mode flag 赋值点**：`is_dragging = true` 只在 `_on_card_drag_started`（1351行）设置。选中→瞄准→释放路径不触发 `drag_started`，故 `is_dragging` 保持 false。
- **修复**：把 `_get_target_at_position` 检查提到 `if not is_dragging` 之前，有 target 时无论是否拖拽都 emit `card_dropped` 并装载。
- **分层验证**：数据层测试 `test_swallow_card.gd` 确认数量守恒通过（`数量守恒: true`），但用户仍报告吞牌 → 问题在 UI 事件未到达数据层，而非数据层回收逻辑。
- **关联**：本根因与前两个根因（`2026-10-31-godot-card-play-new-flow-dice-load-silent-loss` 契约破坏、`2026-10-31-loop-early-exit-skip-resource-recycle` 循环跳过回收）叠加，共同导致"卡牌被吞"。三层根因分别位于数据层、控制层、UI 层，需逐层修复。