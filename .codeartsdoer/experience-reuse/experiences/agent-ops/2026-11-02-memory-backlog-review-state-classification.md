---
id: 2026-11-02-memory-backlog-review-state-classification
title: 记忆库/待办回顾的状态分类与四种误判陷阱
category: agent-ops
nature: methodology
created_at: 2026-11-02T20:49:56
updated_at: 2026-11-02T20:49:56
tags: [memory-review, backlog-audit, state-classification, misjudgment-trap, agent-ops]
keywords: [memory backlog review, state classification, diagnosis-without-fix, workaround-not-root-fix, temporary-vs-final-design, placeholder-not-implemented, retroactive audit, pending item triage, false-closure, status marker]
problem_patterns: [diagnosed-but-unverified-misjudged-as-todo, workaround-misjudged-as-resolved, temporary-state-misjudged-as-bug]
source_sessions: [ses_e63d9057cffefeVlw7B3mi3s5Y]
project: card
severity: medium
quality_score: 79
hit_count: 0
last_hit_at: null
low_quality_hit_count: 0
tier: A
related_experiences:
  - 2026-10-30-retroactive-check-code-first-git-assist
  - 2026-10-31-conversation-compaction-loses-confirmed-constraints
---

# 记忆库/待办回顾的状态分类与四种误判陷阱

## Scenario

项目经过多轮迭代后，记忆库/待办清单中累积了大量条目，状态混杂：有的已解决、有的只诊断未修、有的用 workaround 绕过、有的是临时调试态、有的是占位待实装。当用户要求"回顾哪些问题还没解决、哪些过期可删"时，若仅用"解决/未解决"二分法盘点，会产生多种误判：把"已诊断"当"已修复"、把"有绕过"当"已解决"、把"临时态"当"待修 bug"、把"占位"当"已实现"。

典型触发条件：
1. 项目持续数周以上，记忆/待办条目超过 20 条。
2. 部分条目只记录了问题分析（诊断），未标记是否修复。
3. 部分条目记录了 workaround，但根因未修。
4. 存在标注为"临时调试"的设计字段或占位实现。

## Key Signals

- 记忆文件正文有"诊断""缺陷""问题"字样，但无"已修复""已完成"标记 → **诊断未验证**
- 记忆文件给出了绕过操作（如"删除存档绕过"），但未提及根因修复 → **绕过未根治**
- 记忆文件明确写"临时调试""不是最终设计" → **临时态**，不是待修 bug
- 记忆文件写"占位""未实装""未来特殊处理" → **未实装占位**，不是已实现
- 回顾者若只看标题/摘要分类，会错过上述正文中隐藏的状态信号

## Essence

回顾记忆库时，**状态不是二分的，而是至少五态**：已解决 / 诊断未验证 / 绕过未根治 / 临时态（非 bug）/ 未实装占位 / 真正待办。误判源于只读标题或依赖文件名直觉，未读正文中的状态标记词。每种误判会导致不同的错误行动：误判"已解决"会漏修；误判"待办"会浪费精力去"修"一个本就是临时的设计；误判"已实现"会让占位代码混入正式逻辑。

核心方法：**按正文状态标记词分类，而非按标题/文件名分类；对模糊项必须对照代码验证后再归档或推进。**

## Approach

1. **读索引获取全貌**：先读记忆库索引（MEMORY.md 或 index.md），拿到全部条目清单。
2. **逐条读正文提取状态标记**：对疑似"问题/诊断/待办"的条目，读正文寻找以下标记词：
   - 已解决：`已修复` `已完成` `状态：已完成` `已解决`
   - 诊断未验证：`诊断` `缺陷` `问题` 但无完成标记
   - 绕过未根治：`绕过` `可删除...让...` `排查顺序` 但无根因修复描述
   - 临时态：`临时` `调试` `不是最终设计` `简化设置`
   - 未实装占位：`占位` `未实装` `未来` `待实装`
3. **分三类输出**：
   - 未解决/未验证（核心关注）：诊断未验证 + 绕过未根治 + 真正待办
   - 已解决（仅供回查）：有明确完成标记
   - 可能过期（需确认）：诊断未验证中可能已被后续工作悄悄落地的项
4. **对"诊断未验证"和"可能过期"项对照代码验证**：grep 关键函数/标志位，确认问题是否已悄悄修复。无法确认的，标注"需对照代码核实"而非直接归档。
5. **优先级排序**：明确未实现的需求 > 影响核心体验但未验证的优化 > 临时态（不修，等最终设计）> 占位（等实装时再处理）。
6. **过期判定须谨慎**：只有确认根因系统已重写、或对照代码确认已落地，才建议删除；"通用知识坑"（如引擎导入限制）保留作参考，不算过期。

## Faster Next Time

- 回顾记忆库默认读正文状态标记词，不要只看标题/文件名分类——标题往往只写"问题"不写"已修复"。
- 四个误判红旗：诊断无完成标记、有绕过无根因修复、标"临时"被当 bug、标"占位"被当已实现。
- 对"诊断未验证"项，下一步永远是对照代码验证（grep 关键标志），而非直接当待办推进或当已解决跳过。
- "可能过期"不等于"可删"：通用引擎/工具坑保留作参考；只有项目特定的过时诊断且代码已重写才建议删。
- 临时态项不要去"修"——它本就是设计意图，等最终设计落地时再改（如 slots 字段）。
- 把"绕过未根治"和"已解决"分开列：前者仍有技术债，未来重写相关系统时必须一并处理根因。

## Applicability Boundaries

- **适用**：项目记忆库/待办条目超过 ~15 条、状态混杂时的定期回顾；用户主动要求"盘点未解决问题/清理过期"时；交接前状态梳理。
- **适用**：记忆文件有非统一的状态标记约定（有的写"已完成"有的不写）。
- **不适用**：记忆条目很少（<10）且全部状态清晰；首次创建记忆库。
- **不适用**：需要深度技术验证的单个 bug 排查（此时应直接调试，而非回顾分类）。
- **平台无关**：适用于任何用 Markdown 文件管理记忆/待办的 Agent 或人工流程。
- **与 `retroactive-check-code-first-git-assist` 的关系**：该经验讲"回溯检查代码符合设计意图"的方法论；本经验讲"回溯盘点记忆库条目状态"的方法论。两者互补：本经验识别出"诊断未验证"项后，可用该经验的"代码优先"方法对照代码验证是否已落地。

## Evidence or Examples

- 项目：card（Godot 卡牌游戏），记忆库 ~40 条，回顾后识别出 7 条未解决/未验证、6 条已解决、3 条可能过期。
- **诊断未验证实例**：`project_hit_feedback.md`（2026-10-07）记录了 5 个手感缺陷（P0 Hit Stop 缺失等）并排了优先级，但无任何"已修复"标记。回顾时不能假定已修，也不能假定未修——需对照代码 grep `time_scale|hit_stop|freeze` 验证。
- **绕过未根治实例**：`project_savegame_in_battle_restore_hang.md` 给出 workaround"删除 savegame.json 绕过"，但恢复流程 await/动画卡住的根因未修。归为"已解决"会漏掉技术债。
- **临时态实例**：`project_slots_field_design_intent.md` 明确写"slots=1 是临时调试，不是最终设计"。回顾时不应把它当"需要修成正确值"的 bug，而是等最终设计按敌人类型差异化时再改 JSON。
- **未实装占位实例**：`project_enemy_count_per_battle_type.md` 写"Boss 战 count=2 占位，未来特殊处理"。不应把当前 count=2 当成"Boss 战已实现 2 个敌人"。
- **误判的代价**：若把"诊断未验证"当"已解决"，手感缺陷会一直存在；若把"临时态"当"待办"去修 slots=1，会与未来数据驱动设计冲突。
- 会话 ID：ses_e63d9057cffefeVlw7B3mi3s5Y