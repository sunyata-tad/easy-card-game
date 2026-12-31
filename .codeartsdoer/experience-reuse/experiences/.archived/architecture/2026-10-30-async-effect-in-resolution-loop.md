---
id: 2026-10-30-async-effect-in-resolution-loop
title: 异步效果嵌入结算循环需用信号 await 等待完成
category: architecture
nature: pitfall
created_at: 2026-10-30T16:47:20
updated_at: 2026-10-30T16:55:19
tags: [async, resolution-loop, signal, await, game-logic, archived-merged]
keywords: [async effect, resolution loop, signal await, pending effect, player input, state corruption, game flow, GDScript await]
problem_patterns: [loop-does-not-await-async-effect, state-corruption-from-unawaited-async]
source_sessions: [ses_e74db77ecffeNxQ4H3bGBzbWFf]
project: card
severity: high
quality_score: 88
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-30-async-effect-in-sync-resolve-loop
---

# 异步效果嵌入结算循环需用信号 await 等待完成

> **已归档（合并）**：本经验已合并入 `coding-pattern/2026-10-30-async-effect-in-sync-resolve-loop.md`（主文件）。主文件已吸收本文件的"状态机挂起替代方案"与"重新评估条件"。归档原因：与主文件为同一问题模式（结算循环中异步效果需 await 等待），problem_patterns 与 keywords 高度重叠，引用同一项目实例（逆流效果 / pending_effect_completed 信号）。保留本文件作为合并来源记录。

## Scenario
游戏结算循环（如回合制卡牌游戏的 `_resolve_all_plays`）依次处理每个效果。其中某些效果是异步的——需要等待玩家选牌、选择目标等交互输入才能继续。如果结算循环不等待异步效果完成就处理下一个效果，会导致状态错乱、效果丢失或结算顺序错误。

## Key Signals
- 异步效果（如"逆流"让玩家选牌替换）触发后，循环立即继续处理后续效果，玩家还没选牌结算就结束了。
- 异步效果依赖的状态在效果完成前被后续效果覆盖。
- 无报错，但游戏行为明显异常（玩家选牌窗口弹出时结算已结束）。

## Essence
核心矛盾：**同步结算循环** vs **异步效果（需玩家交互）**。循环默认不暂停，而异步效果需要不确定时间的等待。

两种可选方案：
1. **信号 + await**（推荐）：异步效果完成时发射专用信号（如 `pending_effect_completed`），结算循环在调用异步效果后 `await` 该信号，确保效果完成再继续。
2. **状态机挂起**：将结算循环改为状态机，异步效果完成时驱动状态推进。更通用但实现复杂度高。

方案1 优势：改动小、语义清晰、与现有循环结构兼容。方案2 优势：更易扩展多种异步效果类型，但需重构整个结算流程。

## Approach
1. **识别异步效果**：检查结算循环中每个效果处理函数，确认是否有 `await` 等交互输入（如 `enter_card_select_mode` 等玩家选牌）。
2. **新增完成信号**：在异步效果处理逻辑的末尾（玩家确认后）发射专用信号 `pending_effect_completed`。
3. **循环中 await**：结算循环调用异步效果后，`await pending_effect_completed` 再继续下一个效果。
   ```gdscript
   for play in _pending_plays:
       if play.is_async_effect():
           await _resolve_async_effect(play)  # 或 await pending_effect_completed
       else:
           _resolve_sync_effect(play)
   ```
4. **验证**：回归测试中确认异步效果完成后才处理后续效果，且玩家交互窗口期间结算暂停。

## Faster Next Time
- 审查结算循环时，对每个效果处理函数标注"同步/异步"属性，异步效果必须有对应的完成信号或 await。
- 检查清单：结算循环内是否有 `await`？若调用链深处有交互等待但循环层无 await，即为命中此陷阱。
- 信号命名约定：`pending_<effect>_completed`，便于检索所有异步效果完成点。

## Applicability Boundaries
- **适用**：回合制/结算循环中混入异步效果（需玩家交互、网络请求、动画等待）的场景。
- **不适用**：纯同步结算（所有效果即时完成）；单次异步操作（不在循环中，直接 await 即可）。
- **重新评估条件**：异步效果类型增多、完成条件复杂（多个信号组合）时，考虑迁移到状态机方案。

## Evidence or Examples
- 项目 `card` 的 `battle_controller.gd` 中 `_resolve_all_plays` 循环调用 `_resolve_flow_reversal`（逆流效果），后者调用 `enter_card_select_mode` 等玩家选牌，但循环不等待。新增 `pending_effect_completed` 信号，循环 `await` 后修复。
- 回归测试验证：逆流效果触发后结算暂停，玩家选牌完成后才继续。