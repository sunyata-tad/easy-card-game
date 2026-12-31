---
id: 2026-10-30-retroactive-check-code-first-git-assist
title: 回溯检查方法论：以代码为主、git 提交记录为辅的底层设计核查
category: workflow
nature: methodology
created_at: 2026-10-30T16:22:24
updated_at: 2026-10-30T16:38:12
tags: [回溯检查, 代码审查, git历史, 设计意图, 方法论]
keywords: [retroactive-check, code-first, git-assist, design-intent, bottom-up, trace-check, commit-review, design-conformance]
problem_patterns: [commit-by-commit-review-inefficient, design-intent-drift, surface-check-misses-bugs]
source_sessions: [ses_e74db77ecffeNxQ4H3bGBzbWFf]
project: card
severity: medium
quality_score: 88
utility_score: 90
hit_count: 1
last_hit_at: 2026-11-03T19:56:15
low_quality_hit_count: 0
tier: S
related_experiences:
  - 2026-10-30-turn-flow-refactor-signal-chain-break
  - 2026-10-30-deferred-deduction-precheck-residual
  - 2026-10-30-persistent-state-rebuild-per-cycle
  - 2026-10-30-git-commit-backtrack-design-intent-review
---

# 回溯检查方法论：以代码为主、git 提交记录为辅的底层设计核查

## Scenario

大型项目经过多次迭代后，需要回溯检查历史提交是否符合核心设计意图（如"对象全程复用、不额外实例化"）。最初采用"逐个提交查看 diff"的方式，能确认每个提交的改动内容，但效率低且容易停留在表面——只看到"改了什么"，忽略"当前整体代码是否在底层符合要求"。

实际执行中发现：逐提交检查 ~20 个提交均"符合设计意图"，但转为直接读代码后，立即发现 3 个隐藏 Bug（信号断链、能量检查、状态生命周期），这些 Bug 无法通过单个提交 diff 发现，是多个提交累积演化所致。

## Key Signals

- **痛点**：逐提交检查通过率高，但用户仍觉"不放心"，要求"观察所有复杂设计是否在底层符合要求"
- **瓶颈**：提交 diff 只显示增量，无法反映多个提交叠加后的最终状态
- **转折信号**：用户明确要求"改为主要查看场景、脚本代码，以 git 提交记录作为辅助"
- **效果对比**：代码优先方式在同等时间内发现 3 个 Bug，提交优先方式发现 0 个

## Essence

**核心方法**：回溯检查应以"当前代码的底层逻辑"为第一视角，git 提交记录仅作辅助时间线。原因是：设计意图的违反往往不是单个提交造成，而是多个"看似合理"的提交累积演化所致（如 A 提交引入信号、B 提交重构流程绕过信号、单独看 A/B 都合理）。

**两层核查**：
1. **底层代码核查**（主）：直接读核心文件，对照设计意图检查每个关键路径
2. **提交时间线辅助**（辅）：用 git log 理解演化历史，但不作为判断符合性的主要依据

## Approach

1. **明确设计意图**：用一句话概括核心约束（如"卡牌对象全程复用，不额外实例化"）
2. **定位核心文件**：按设计意图涉及的关键词 `grep` 定位（如 `create_card_node`、`queue_free`、`reparent`）
3. **直接读代码**：并行读取核心文件的关键方法，对照设计意图逐条核查
4. **发现疑点即询问**：对"未理解或记录不清晰的设计"与用户交流核查（避免假设）
5. **git 辅助**：仅在需要理解"为何这样写"时查看对应提交的 commit message 和 diff
6. **运行时验证**：编写测试验证关键路径（节点复用、能量扣减、状态流转）
7. **增量提交**：每个修复立即提交，保持回溯可追踪

## Faster Next Time

- 回溯检查默认从"读核心代码"开始，而非从"git log 第一个提交"开始
- 检查清单：设计意图 → 核心文件 → 关键方法 → 运行时验证
- 对"多个提交累积导致"的 Bug，只看单个 diff 永远找不到——必须看最终代码状态
- 与用户交流核查设计点：把"大部分逻辑与用户交流"作为默认模式，减少错误假设
- 反模式：逐提交检查 ~20+ 个提交时，警惕"全部通过"的结论，转而直接读代码

## Applicability Boundaries

- **适用**：经过多次迭代、需要验证整体符合设计意图的项目回溯
- **适用**：核心设计意图明确且可量化检查（如"对象复用"、"不额外实例化"）
- **不适用**：需要理解单个提交"为什么这样改"的考古场景（此时提交 diff 是主视角）
- **不适用**：检查特定提交是否引入回归（此时二分 + 逐提交更高效）
- **ROI**：代码优先在同等时间发现更多累积性 Bug；提交优先更适合单点回归定位
- **与 `git-commit-backtrack-design-intent-review` 的关系**：该经验描述完整的逐提交回溯审查工作流（从 git log 开始定位多次修复区域），本经验是其方法论升级——指出"代码优先"比"提交优先"更能发现累积性 Bug。两者互补：先用该经验定位关注区域，再用本经验的"直接读代码"方法验证当前状态。

## Evidence or Examples

- 项目：Godot 卡牌游戏，回溯检查 ~40 个提交是否符合"卡牌对象全程复用"设计意图
- 阶段1（提交优先）：逐个查看 diff，~20 个提交均"符合"，耗时约 1 小时
- 阶段2（代码优先）：直接读 ui_controller.gd / battle_controller.gd / buff_manager.gd，发现 3 个 Bug
- 发现的 Bug：on_turn_start 信号断链（8d03bfc2）、能量检查用当前量（1a9881c3）、敌人牌组每回合重建（43537845）
- 用户反馈："改为主要查看场景、脚本代码，以 git 提交记录作为辅助，观察所有复杂设计是否在底层符合要求"
- 反模式验证：3 个 Bug 均为多提交累积所致，单个 diff 无法发现