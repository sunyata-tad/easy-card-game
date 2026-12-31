---
id: 2026-11-02-memory-review-unresolved-stale-classify
title: 定期回顾记忆库：未解决/已解决/可能过期三分类核对代码状态再更新
category: workflow
nature: methodology
created_at: 2026-11-02T22:15:18
updated_at: 2026-11-02T22:22:02
tags: [memory, review, workflow, debt, classify, verify-against-code]
keywords: [memory review, unresolved issues, stale memory, classify three buckets, verify against code, update memory, lost requirement, follow-up, technical debt]
problem_patterns: [requirements-dropped-between-sessions, memory-stale-after-refactor, unverified-fix-claims]
source_sessions: [ses_e63d9057cffefeVlw7B3mi3s5Y]
project: card-godot
severity: medium
quality_score: 82
utility_score: 85
hit_count: 2
last_hit_at: 2026-11-23T23:25:00
low_quality_hit_count: 0
tier: S
related_experiences: [2026-10-30-godot-dev-verify-artifacts-cleanup-checklist, 2026-09-09-dead-code-removal-systematic-flow]
---

# 定期回顾记忆库：未解决/已解决/可能过期三分类核对代码状态再更新

## Scenario

长周期项目里，用户多次提需求/问题，部分被实现、部分被跳过、部分"以为修了但没验证"、部分因后续重构已过期。记忆库（MEMORY.md 索引 + 各 `.md` 文件）只增不删，逐渐积累"不知道哪些还活着"的债。需要一个低频但定期的回顾动作把这些债清出来，避免：
- 已完成的需求被重复实现；
- 未完成的需求被永久遗忘（记忆只存骨架，完整描述丢失）；
- 过期记忆误导后续判断（如引用已不存在的字段/文件）。

## Key Signals

- 用户主动问"我们有什么问题没被解决/没验证/过期了"。
- 记忆文件里只有需求骨架，没有完成标记、没有最终效果描述、没有代码核对结论。
- 记忆引用的符号（函数/字段/文件）在当前代码里已不存在。
- 多份记忆描述同一需求的不同阶段，状态不一致。

## Essence

回顾不是"读一遍记忆"，而是**对每条带"问题/待办/诊断"性质的记忆，去代码里核对当前真实状态，再分三类处置**：

1. **未解决/未验证**：代码里确实没实现或没验证 → 列为待推进项，补回完整需求描述（避免下次又丢）。
2. **已解决/已修复**：代码里已实现且有完成标记 → 标记无需再关注。
3. **可能过期**：引用的符号/文件已不存在，或后续重构已改变前提 → 确认后删除或改写，不要"留着万一有用"。

关键纪律：
- **不要脑补补全用户没说过的细节**——记忆丢了就是丢了，让用户重述完整需求再补写，不靠猜。
- **核对要落到代码**（grep/读实现），不能只看记忆里的"已完成"字样。
- **过期的删而非留**：留着会污染未来检索，且让人误以为前提还成立。

## Approach

1. 读记忆索引（MEMORY.md），列出所有条目。
2. 挑出带"问题/诊断/待办/未实装/临时/待验证"信号的文件，逐个读全文。
3. 对每条，去代码里核对：
   - grep 记忆引用的函数/字段/文件是否还存在；
   - 读相关实现确认是否已落地、是否走的是通用机制而非特化硬编码；
   - 若记忆写了"已完成 YYYY-MM-DD"，确认代码确实有对应改动且仍生效（未被后续重构覆盖）。
4. 三分类输出表格：未解决/已解决/可能过期，每条注明状态依据。
5. 对"未解决"且记忆只存骨架的，**请用户重述完整需求与最终效果**，再补写进记忆（保留来源）。
6. 对"可能过期"的，确认后删除记忆文件 + 更新索引；对引用符号过期的，改写为实际符号。
7. 让用户决定推进哪一项，不要自行优先级排序后直接动手。

## Faster Next Time

- 回顾时先扫记忆文件名/描述里的状态词（已完成/已修复/未实装/临时/待办），快速分流，再只精读待核对的那批。
- 核对代码用 grep 找符号 + 读关键函数体，不要全文读所有相关文件。
- 发现"记忆只存骨架"时立即请用户重述，不要试图从历史对话/代码反推用户原始意图。
- 过期记忆确认后直接删，不要"先留着标记过期"——留着仍会被检索注入。

## Applicability Boundaries

- 适用于：记忆库只增不删、跨会话需求易丢失、项目经历多轮重构的长周期项目。
- 不适用于：单会话一次性任务、记忆库很小且全部新鲜、没有代码可核对（纯设计阶段）。
- 频率：低频定期（如每若干会话一次，或用户主动发起），不要每会话都做（成本高）。

## Evidence or Examples

- 本次回顾产出三分类：未解决 7 项（buff 小框未实现/手感缺陷未验证/存档恢复未根治/布局待办/slots 临时/Boss 未实装等）、已解决 6 项、可能过期 3 项。
- 发现 `project_buff_explanation_small_box.md` 只存需求骨架（放哪/何时显示/数据从哪来），丢了用户对"最终效果"的描述 → 请用户重述三部分需求后补写。
- 发现记忆引用 `globals.gd` 的 `card_tag_trans` 字典，grep 确认当前项目不存在（实际由 `card_info_box.gd` 的 `TAG_CN` + `data/tags.json` 承担）→ 标记过期并改写。
- 推进 buff 小框任务时，先核对代码实际完成度（手牌≈60%/结算≈30%/对拼=0%），再按 C→A→B 顺序收尾。