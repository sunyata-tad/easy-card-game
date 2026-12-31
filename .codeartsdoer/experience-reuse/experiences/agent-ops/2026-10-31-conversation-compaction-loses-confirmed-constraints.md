---
id: 2026-10-31-conversation-compaction-loses-confirmed-constraints
title: 对话压缩后已确认设计约束丢失导致实现偏差
category: agent-ops
nature: pitfall
created_at: 2026-10-31T01:17:25
updated_at: 2026-10-31T01:17:25
tags: [context-management, conversation-compaction, design-constraint, ai-agent]
keywords: [conversation compaction, context loss, design constraint, confirmed decision, implementation drift, re-confirmation, compaction event, context window]
problem_patterns: [confirmed-constraint-loss-after-compaction, implementation-drift-from-original-intent]
source_sessions: [ses_e72360345ffeOFLWBhdbU2HfTl]
project: card
severity: high
quality_score: 78
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences: []
---

# 对话压缩后已确认设计约束丢失导致实现偏差

## Scenario

在长周期 AI 辅助开发会话中，对话历史因超出上下文窗口限制而被压缩（compaction）。压缩后，AI 继续执行任务时，丢失了用户在此前已明确确认的关键设计约束，导致实现方向与原始意图产生偏差。

典型触发条件：
1. 会话持续较长，包含多轮设计讨论和确认。
2. 上下文窗口接近上限，系统自动执行对话压缩。
3. 压缩后 AI 继续执行实现任务，但未重新核对已确认的约束。

## Key Signals

1. AI 在压缩后开始实现一个与此前确认方向矛盾的方案。
2. 用户发现 AI 的实现偏离了已确认的约束，需要纠正。
3. AI 自身未意识到丢失了上下文，对纠正感到"意外"。
4. 压缩后的对话中，原有的约束条件不再出现或被弱化为模糊描述。

## Essence

对话压缩机制在保留"做了什么"的同时，可能丢弃"为什么这样做"和"用户明确确认了什么"。已确认的设计约束（尤其是带条件的约束，如"仅当 X 时才 Y"）在压缩后容易被简化为无条件的模糊陈述，甚至完全丢失。AI 不会主动检测这种丢失，会基于压缩后的残缺上下文继续执行，产生实现偏差。

核心问题：**压缩保摘要但不保约束的精确性和条件性。**

## Approach

1. **压缩前**：在对话中维护一个"已确认设计约束"清单，使用紧凑格式（如 `- [x] 约束内容（条件）`），使其在压缩时更可能被保留。
2. **压缩后立即执行约束核对**：在压缩事件发生后、继续实现前，显式列出所有已确认约束并请用户确认是否仍然有效。
3. **实现前对照检查**：在开始实现任何功能前，将实现方案与约束清单逐条对照，发现矛盾时暂停并询问用户。
4. **带条件约束需完整保留**：对于"仅当 A 时 B"类约束，确保条件和结论作为一个整体被保留，不可拆分。

## Faster Next Time

- 在会话中用固定格式标记已确认约束：`[CONFIRMED] 约束内容（条件）`，便于压缩后检索。
- 压缩后第一步永远是：搜索 `[CONFIRMED]` 标记，确认所有约束仍在上下文中。
- 若发现约束丢失，立即请用户重新陈述，不要基于残缺上下文猜测。
- 对带条件的约束（"仅当...时..."），警惕压缩将其简化为无条件陈述。

## Applicability Boundaries

- **适用**：长周期 AI 辅助开发会话（超过上下文窗口 60% 利用率）；包含多轮设计决策和用户确认的会话；使用自动对话压缩机制的 Agent 平台。
- **不适用**：短会话（无压缩发生）；无设计约束讨论的纯执行任务；用户全程在场实时纠正的会话。

## Evidence or Examples

- 在 card 项目战斗 UI 布局重构会话中，用户确认了约束"前 8 位不变仅限于超过 8 个敌人时"。对话压缩后，AI 丢失了"仅限于超过 8 个时"这一条件，将约束误解为"前 8 位永远不变"，导致实现方向偏差，用户需要纠正。
- 会话 ID：ses_e72360345ffeOFLWBhdbU2HfTl，涉及 506 条消息的长周期开发会话。