---
id: 2026-10-30-stale-state-field-condition-failure
title: 依赖未同步状态字段导致条件判断失效
category: debugging
nature: pitfall
created_at: 2026-10-30T16:47:20
updated_at: 2026-10-30T16:55:19
tags: [state-sync, stale-field, condition, game-logic, archived-merged]
keywords: [stale state, unsynced field, current_intent, pending_plays, derived data, condition failure, effect trigger, set_intent, inference from pending]
problem_patterns: [condition-depends-on-stale-field, derived-data-not-recomputed]
source_sessions: [ses_e74db77ecffeNxQ4H3bGBzbWFf]
project: card
severity: high
quality_score: 82
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-30-stale-state-dependency-after-refactor
---

# 依赖未同步状态字段导致条件判断失效

> **已归档（合并）**：本经验已合并入 `debugging/2026-10-30-stale-state-dependency-after-refactor.md`（主文件）。主文件已吸收本文件的"两种修复思路（补回字段设置 vs 从权威源推断）"与"派生数据未随权威数据更新的泛化视角"。归档原因：与主文件为同一问题模式（current_intent 字段在新流程下未设置导致杀意/截除效果静默失效），problem_patterns 与 keywords 高度重叠，引用同一项目实例。保留本文件作为合并来源记录。

## Scenario
游戏逻辑中某效果的条件判断依赖一个状态字段（如 `current_intent`）。该字段本应在 AI 决策时由 `set_intent()` 设置，但新流程（如 AI 选牌后直接进入 `_pending_plays`）跳过了 `set_intent()` 调用。结果字段保持旧值或为 null，条件判断永远不成立，效果静默失效。

## Key Signals
- 效果（如"杀意"、"截除"）从未触发，但无报错。
- 条件判断的字段值始终为 null 或旧值，与实际游戏状态不符。
- `grep` 该字段的写入点，发现新流程路径未调用写入方法。

## Essence
根因链：新流程改变了状态设置路径（跳过 `set_intent()`），但效果条件判断仍依赖旧字段 → 字段未同步 → 条件失效 → 效果静默不触发。

这是一个"状态字段与派生数据不一致"的跨层问题：症状在效果触发层，根因在 AI 决策层的状态设置遗漏。字段 `current_intent` 是 `set_intent()` 的派生数据，但新流程直接操作 `_pending_plays` 而未同步派生字段。

两种修复思路：
1. **补回字段设置**：在新流程中调用 `set_intent()`（治标，需确保所有路径都补）。
2. **从权威数据源推断**（推荐）：效果条件改为从 `_pending_plays`（权威数据）推断意图，而非依赖可能未同步的 `current_intent` 字段（治本，消除同步依赖）。

## Approach
1. **定位失效条件**：找到不触发的效果，检查其条件判断依赖哪个状态字段。
2. **追踪字段写入点**：`grep` 该字段的所有赋值/写入位置，确认新流程是否跳过写入。
3. **选择修复**：
   - 若字段是权威数据且有明确同步点 → 补回同步调用。
   - 若存在更权威的数据源（如 `_pending_plays`）→ 条件改为从权威源推断，消除对可能未同步字段的依赖。
4. **验证**：回归测试覆盖新流程下效果正常触发；检查其他效果是否依赖同一字段。

## Faster Next Time
- 审查效果条件判断时，对每个依赖的状态字段追问"谁负责设置？所有流程路径都设置了吗？"
- 代码审查检查清单：新增流程路径时，列出该路径跳过的原有状态设置调用，评估是否有效果依赖这些字段。
- 优先从权威数据源推断，而非依赖中间派生字段，减少同步点维护成本。

## Applicability Boundaries
- **适用**：状态字段由特定方法设置，但部分流程路径跳过设置；效果/逻辑依赖该字段做条件判断。
- **不适用**：字段在所有路径都正确同步；字段本身就是权威数据源。
- **泛化**：此模式适用于任何"派生数据未随权威数据更新"的场景（缓存失效、视图未刷新等）。

## Evidence or Examples
- 项目 `card` 中 `current_intent` 本由 `set_intent()` 设置，新 AI 流程选牌后直接进 `_pending_plays` 未调用 `set_intent()`。"杀意"/"截除"效果依赖 `current_intent` 判断，永远不触发。改为从 `_pending_plays` 推断意图后修复。
- 回归测试验证新流程下效果正常触发。