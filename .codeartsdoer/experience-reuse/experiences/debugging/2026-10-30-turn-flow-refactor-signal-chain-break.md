---
id: 2026-10-30-turn-flow-refactor-signal-chain-break
title: 回合流程重构后 on_turn_start buff 信号链断裂的定位与修复
category: debugging
nature: pitfall
created_at: 2026-10-30T16:22:24
updated_at: 2026-10-30T16:22:24
tags: [回合流程重构, 信号断链, buff-tick, 状态机, godot]
keywords: [on_turn_start, player_turn_start, start_new_turn, tick_buffs, signal-break, turn-flow, regen-buff, refactor-regression]
problem_patterns: [refactor-signal-chain-break, callback-path-orphaned, tick-trigger-lost]
source_sessions: [ses_e74db77ecffeNxQ4H3bGBzbWFf]
project: card
severity: high
quality_score: 88
utility_score: 82
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-30-retroactive-check-code-first-git-assist
  - 2026-10-06-godot-signal-defined-but-unconnected-feedback-gap
---

# 回合流程重构后 on_turn_start buff 信号链断裂的定位与修复

## Scenario

回合制游戏中，buff 系统通过 `trigger_timing: "on_turn_start"` 标记需要在回合开始时触发的效果（如再生 regen 每回合治疗）。触发路径为：`turn_manager.start_new_turn(true)` → `player_turn_start` 信号 → `_on_player_turn_start()` → `_tick_buffs_on_turn_start()`。

当回合流程从"实时结算"重构为"按下回合开始按钮结算"时，新流程不再调用 `start_new_turn(true)`，导致整条信号链断裂，所有 on_turn_start buff 永远不触发。此类 Bug 的危险在于：功能表面正常（战斗能进行），但特定 buff 静默失效，不易被常规测试发现。

## Key Signals

- **误导性信号**：战斗流程正常运转，无报错、无异常日志
- **真正的信号**：拥有 regen buff 的角色血量在回合开始时不恢复
- **定位线索**：`grep start_new_turn` 发现只有 `start_new_turn(false)` 被调用（旧流程敌人回合），`start_new_turn(true)` 零调用
- **二次确认**：`grep player_turn_start` 信号的 emit 点只在 `start_new_turn` 内，信号永不触发

## Essence

**根因链**：流程重构改变了状态转换路径（DRAW_PHASE → TURN_PREPARE → ENEMY_SELECT → PLAYER_SELECT → RESOLVING），但 buff tick 的触发仍依赖旧路径上的信号。新流程绕过了信号 emit 点，导致回调成为孤儿。

**核心约束**：buff 的 tick 触发必须绑定到**新流程必然经过的状态**，而非依赖可能被绕过的中间信号。回合开始 tick 应挂在 DRAW_PHASE（每回合必然进入），而非挂在可能被重构掉的 player_turn_start 信号。

## Approach

1. **定位所有 tick 触发路径**：`grep tick_buffs` 找到所有调用点，确认每个 timing（on_turn_start / on_turn_end）都有对应触发
2. **反向追踪信号 emit**：对每个 tick 调用，`grep` 其上层信号，再 `grep` 信号的 emit 点，确认 emit 在新流程中必然执行
3. **修复**：将 tick 调用直接放入状态处理方法（如 `_on_draw_phase`），不依赖中间信号
4. **时序约束**：on_turn_start tick 应在能量恢复之后、抽牌之前触发（再生先生效再抽牌）
5. **验证**：编写测试给角色添加 regen buff，扣血后触发新回合，检查血量是否恢复

## Faster Next Time

- 回合流程重构后，立即 `grep` 所有 `tick_buffs` / `on_turn_start` / `on_turn_end` 调用，确认触发路径完整
- 检查清单：对每个 `start_new_turn` 调用点，确认其 is_player 参数与新流程的回合开始语义一致
- 信号链审查：`信号 emit 点 → 信号 connect 点 → 最终回调`，三层都必须在新流程中可达
- 编写 buff tick 冒烟测试：每种 trigger_timing 至少一个 buff，回合切换后验证效果生效

## Applicability Boundaries

- **适用**：任何涉及回合/阶段流程重构的项目，特别是用状态机驱动且 buff/效果依赖信号触发的架构
- **不适用**：直接在状态处理方法中调用 tick 的架构（无中间信号层，重构不会断链）
- **前提**：项目有明确的 trigger_timing 分类（on_turn_start / on_turn_end / passive 等）

## Evidence or Examples

- 项目：Godot 卡牌游戏（GDScript）
- Bug 提交：`8d03bfc2` 修复 on_turn_start buff 不触发
- 验证测试：`9921ad96` 添加 regen buff 验证，HP 44 → 47（恢复3点，stacks=3 × value=1）
- 修复前代码：`_on_draw_phase` 中无 tick 调用，`_on_player_turn_start` 通过 `player_turn_start` 信号触发但该信号永不 emit
- 修复后代码：`_on_draw_phase` 中在 `regen_energy` 之后、`draw_cards` 之前直接调用 `_tick_buffs_on_turn_start(player_manager)` 和遍历敌人
- 同时清理：`_on_player_turn_start` 死代码、`remove_at_turn_end` 重复调用