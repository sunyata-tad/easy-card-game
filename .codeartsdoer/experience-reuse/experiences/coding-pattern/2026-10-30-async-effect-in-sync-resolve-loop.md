---
id: 2026-10-30-async-effect-in-sync-resolve-loop
title: 异步效果在同步结算循环中的等待模式——pending 标志 + 信号 + await
category: coding-pattern
nature: technique
created_at: 2026-10-30T16:38:12
updated_at: 2026-10-30T17:07:23
tags: [async-await, resolve-loop, pending-signal, gdscript, effect-system, state-machine-alternative]
keywords: [async-effect, sync-loop, await, pending-flag, pending_effect_completed, enter_card_select_mode, _resolve_all_plays, signal-wait, gdscript-await, coroutine-in-loop, state-machine-suspend, resolution-loop]
problem_patterns: [async-effect-skipped-in-sync-loop, sync-loop-does-not-await-async, effect-requires-player-input-during-resolve, loop-does-not-await-async-effect, state-corruption-from-unawaited-async]
source_sessions: [ses_e741efbbcffeaKADHGRBnTMXOo, ses_e74db77ecffeNxQ4H3bGBzbWFf]
project: card
severity: high
quality_score: 86
hit_count: 1
last_hit_at: 2026-11-01T04:44:15
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-30-async-effect-in-resolution-loop
  - 2026-10-30-turn-flow-refactor-signal-chain-break
  - 2026-10-16-effect-system-three-layer-hook-chain-architecture
  - 2026-10-07-gdscript-async-function-await-required
---

# 异步效果在同步结算循环中的等待模式——pending 标志 + 信号 + await

## Scenario

回合制游戏中，结算循环（resolve loop）按速度依次结算每个单位的出牌。大多数效果是同步的（造成伤害、施加 buff），结算循环直接执行即可。但某些效果需要**异步等待玩家交互**（如"逆流"效果让玩家从手牌选一张牌丢弃），此时结算循环必须暂停等待玩家选择完成后才能继续下一个单位的结算。

若结算循环不等待异步效果完成就直接继续，该效果会被跳过或在不正确的时机执行，导致效果静默失效或结算顺序错乱。

## Key Signals

1. **效果静默失效**：需要玩家选牌的效果（如逆流）在结算中从未触发，但无报错。
2. **异步函数在同步循环中被调用**：`enter_card_select_mode()` 内部有 `await` 等待玩家选牌，但调用它的 `_resolve_all_plays()` 循环不 `await` 该调用。
3. **结算继续但效果未完成**：日志显示逆流效果开始执行后，下一个单位的结算立即开始，玩家选牌 UI 仍在等待。
4. **GDScript 语义**：GDScript 中调用含 `await` 的函数但不 `await` 该调用，函数会立即返回一个 `Signal`/`Variant`，调用方继续执行——异步函数体在后台执行，调用方不等待。

## Essence

**GDScript 异步语义**：当一个函数内部包含 `await`（等待信号或协程），该函数成为协程。调用协程时：
- **`await coroutine_func()`**：调用方暂停，直到协程完成才继续。
- **`coroutine_func()`（不 await）**：调用方立即继续，协程在后台执行——两者并行。

**核心约束**：结算循环中若有任何效果需要异步等待（玩家输入、动画完成、延迟），循环必须 `await` 该效果的执行。但循环本身是 `for` 循环按序结算，不能简单地在每次迭代 `await`——需要一个**协调机制**让循环知道异步效果何时完成。

**模式：pending 标志 + 完成信号 + await**

```
# 结算循环
for play in sorted_plays:
    if play.has_async_effect:
        _pending_effect = true
        _execute_async_effect(play)  # 不 await，后台执行
        await pending_effect_completed  # 等待异步效果完成信号
    else:
        _execute_sync_effect(play)  # 同步直接执行

# 异步效果完成后
func _on_async_effect_done():
    _pending_effect = false
    pending_effect_completed.emit()
```

## Approach

1. **识别异步效果**：`grep await` 在效果系统中找出所有含 `await` 的效果处理函数，标记为异步效果。
2. **检查结算循环**：读取结算循环（如 `_resolve_all_plays`），确认对异步效果的调用是否被 `await`。
3. **添加协调机制**：
   - 声明 `var _pending_effect: bool = false` 标志。
   - 声明 `signal pending_effect_completed` 完成信号。
   - 结算循环中遇到异步效果时：设 `_pending_effect = true` → 启动异步效果（不 await）→ `await pending_effect_completed`。
   - 异步效果回调中：设 `_pending_effect = false` → `emit pending_effect_completed`。
4. **处理超时/取消**：若玩家可能取消选牌，异步效果回调仍必须 emit 完成信号（携带"已取消"标志），否则循环永久阻塞。
5. **验证**：编写测试让结算序列中包含异步效果，确认效果完成后下一个单位才结算。

## Faster Next Time

- **grep await 定位异步效果**：`grep -rn "await" scripts/effects/` 找出所有异步效果，结算循环必须处理这些。
- **检查循环是否 await**：若结算循环中调用效果处理函数但不 `await`，且该函数内部有 `await`，几乎必然是 Bug。
- **信号 + 标志 vs 直接 await**：若异步效果可直接 `await` 返回（如 `await some_func()`），无需信号机制；只有当异步效果通过 UI 回调间接完成时才需要 pending + signal 模式。
- **防死锁检查**：确认异步效果的完成回调在所有路径（成功、取消、超时）都会 emit 完成信号。

## Applicability Boundaries

- **适用**：结算/处理循环中需要等待异步用户交互（选牌、选目标、确认对话框）的效果系统；GDScript/Python 等有协程但循环本身是同步 `for` 的场景。
- **不适用**：所有效果都是同步的（无需等待机制）；异步效果通过直接 `await` 即可完成（回调路径简单，无需信号协调）；整个结算循环本身已是协程且每步都 `await`（天然异步，无需额外机制）。
- **GDScript 特定**：GDScript 的 `await` 等待信号或协程，不 await 调用协程时函数立即返回——这一语义是本模式的根因。

## 替代方案与重新评估

- **状态机挂起**：将结算循环改为状态机，异步效果完成时驱动状态推进。更通用、易扩展多种异步效果类型，但实现复杂度高、需重构整个结算流程。
- **直接 await**：若异步效果可直接 `await` 返回（如 `await some_func()`），无需信号机制；只有当异步效果通过 UI 回调间接完成时才需要 pending + signal 模式。
- **重新评估条件**：异步效果类型增多、完成条件复杂（多个信号组合）时，考虑从 pending+signal 模式迁移到状态机方案。

## Evidence or Examples

本项目（Godot 4 卡牌游戏 `card`）的修复实例：

- **异步效果**："逆流"（reverse_flow）效果让玩家从手牌选一张牌丢弃，通过 `enter_card_select_mode()` → `await card_selected` 等待玩家选牌。
- **Bug**：`_resolve_all_plays()` 中 `for play in sorted_plays:` 循环调用 `effect_resolver.resolve_effects()` 时不 `await`，逆流效果的 `enter_card_select_mode()` 在后台执行，循环立即继续下一个单位的结算。
- **修复提交**：`0b8fbc7b` 新增 `signal pending_effect_completed` 和 `var _pending_effect: bool` 标志；结算循环中遇到异步效果时 `await pending_effect_completed`；`_on_card_selected` 回调中 `pending_effect_completed.emit()`。
- **验证**：resolve_flow 测试通过，确认逆流效果完成后下一个单位才结算。